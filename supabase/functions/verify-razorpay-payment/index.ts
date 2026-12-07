// ============================================================================
// Edge Function: verify-razorpay-payment (TEST MODE ONLY)
// Performs server-side HMAC-SHA256 verification and confirms payment capture
// directly against Razorpay API before marking captured or creating booking.
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import { verifyRazorpayPaymentSignature } from '../_shared/pricing-core.ts';
import {
  CORS_HEADERS,
  finalizeBookingFromQuote,
  getRazorpayTestEnv,
  getServiceSupabaseClient,
  jsonResponse,
  requireAuthenticatedProfile,
} from '../_shared/supabase-edge.ts';

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS_HEADERS });
  }
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed.' }, 405);
  }

  try {
    const adminClient = getServiceSupabaseClient();
    const auth = await requireAuthenticatedProfile(req, adminClient, ['customer']);
    if ('error' in auth) return auth.error;

    const rzpCheck = getRazorpayTestEnv(false);
    if (!rzpCheck.configured) {
      return jsonResponse({ error: 'Payment verification service is unavailable.' }, 503);
    }

    const body = await req.json().catch(() => ({}));
    const quoteId = String(body?.quoteId || '').trim();
    const orderId = String(body?.razorpay_order_id || '').trim();
    const paymentId = String(body?.razorpay_payment_id || '').trim();
    const signature = String(body?.razorpay_signature || '').trim();

    if (!quoteId || !orderId || !paymentId || !signature) {
      return jsonResponse({ error: 'Incomplete payment verification payload.' }, 400);
    }

    const { data: payRow } = await adminClient
      .from('payments')
      .select('*')
      .eq('quote_id', quoteId)
      .eq('customer_id', auth.profile.id)
      .eq('razorpay_order_id', orderId)
      .maybeSingle();

    if (!payRow) {
      return jsonResponse({ error: 'Matching payment order not found for your account.' }, 404);
    }

    const { data: quoteRow } = await adminClient
      .from('booking_price_quotes')
      .select('*')
      .eq('id', quoteId)
      .eq('customer_id', auth.profile.id)
      .maybeSingle();

    if (!quoteRow) {
      return jsonResponse({ error: 'Associated quote not found.' }, 404);
    }

    // 1. Verify HMAC-SHA256 signature on backend using RAZORPAY_KEY_SECRET
    const sigValid = await verifyRazorpayPaymentSignature({
      orderId,
      paymentId,
      signature,
      keySecret: rzpCheck.keySecret,
    });
    if (!sigValid) {
      await adminClient
        .from('payments')
        .update({
          payment_status: 'failed',
          failure_reason: 'Signature verification failed.',
          updated_at: new Date().toISOString(),
        })
        .eq('id', payRow.id)
        .neq('payment_status', 'captured');
      return jsonResponse({ error: 'Payment signature verification failed.' }, 400);
    }

    // 2. Verify live payment status & amount directly with Razorpay Test API
    const authHeader = `Basic ${btoa(`${rzpCheck.keyId}:${rzpCheck.keySecret}`)}`;
    const rzpRes = await fetch(`https://api.razorpay.com/v1/payments/${encodeURIComponent(paymentId)}`, {
      method: 'GET',
      headers: { Authorization: authHeader, Accept: 'application/json' },
    });
    const rzpPayment = await rzpRes.json().catch(() => null);
    if (!rzpRes.ok || !rzpPayment) {
      return jsonResponse({ error: 'Unable to confirm payment status with payment gateway.' }, 502);
    }

    if (
      rzpPayment.order_id !== orderId ||
      Number(rzpPayment.amount) !== Number(quoteRow.total_amount_paise) ||
      String(rzpPayment.currency || '').toUpperCase() !== 'INR'
    ) {
      return jsonResponse({ error: 'Payment amount or order mismatch detected.' }, 400);
    }

    if (rzpPayment.status !== 'captured') {
      const nextStatus = rzpPayment.status === 'authorized' ? 'authorized' : 'failed';
      await adminClient
        .from('payments')
        .update({
          razorpay_payment_id: paymentId,
          razorpay_signature_verified: true,
          payment_status: nextStatus,
          failure_reason: nextStatus === 'failed' ? 'Payment was not captured.' : null,
          updated_at: new Date().toISOString(),
        })
        .eq('id', payRow.id)
        .neq('payment_status', 'captured');

      return jsonResponse(
        {
          error: nextStatus === 'authorized'
            ? 'Payment is authorized and awaiting capture confirmation.'
            : 'Payment failed or was not captured.',
          paymentStatus: nextStatus,
        },
        409,
      );
    }

    // 3. Mark captured idempotently and record gateway fee/tax transparency (never deducted from driver 75%)
    const feePaise = Math.max(0, Math.round(Number(rzpPayment.fee || 0)));
    const taxPaise = Math.max(0, Math.round(Number(rzpPayment.tax || 0)));
    const { data: updatedPay, error: updErr } = await adminClient
      .from('payments')
      .update({
        razorpay_payment_id: paymentId,
        razorpay_signature_verified: true,
        payment_status: 'captured',
        gateway_fee_paise: feePaise,
        gateway_tax_paise: taxPaise,
        net_gateway_settlement_paise: Number(quoteRow.total_amount_paise) - feePaise,
        razorpay_payment_method: rzpPayment.method ? String(rzpPayment.method) : null,
        failure_reason: null,
        updated_at: new Date().toISOString(),
      })
      .eq('id', payRow.id)
      .select('*')
      .single();

    if (updErr || !updatedPay) {
      return jsonResponse({ error: 'Unable to record verified payment.' }, 500);
    }

    const booking = await finalizeBookingFromQuote(adminClient, quoteRow, updatedPay.id);
    return jsonResponse({
      verified: true,
      testMode: true,
      booking,
      payment: { ...updatedPay, booking_id: booking.id },
      quote: { ...quoteRow, booking_id: booking.id, quote_status: 'consumed' },
    });
  } catch (err) {
    return jsonResponse({ error: err instanceof Error ? err.message : 'Unable to verify payment.' }, 500);
  }
});
