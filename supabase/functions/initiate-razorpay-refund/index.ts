// ============================================================================
// Edge Function: initiate-razorpay-refund (TEST MODE ONLY, Admin Required)
// Initiates an idempotent refund for a verified captured Razorpay payment
// when the booking is not Completed, cancels the booking, and voids unpaid earnings.
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import {
  CORS_HEADERS,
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
    const auth = await requireAuthenticatedProfile(req, adminClient, ['admin']);
    if ('error' in auth) return auth.error;

    const rzpCheck = getRazorpayTestEnv(false);
    if (!rzpCheck.configured) {
      return jsonResponse({ error: 'Razorpay Test Mode credentials are not configured.' }, 503);
    }

    const body = await req.json().catch(() => ({}));
    const paymentId = String(body?.paymentId || '').trim();
    const reason = String(body?.reason || 'Booking cancelled refund').trim().slice(0, 120);
    if (!paymentId) {
      return jsonResponse({ error: 'Payment ID is required.' }, 400);
    }

    const { data: payRow, error: payErr } = await adminClient
      .from('payments')
      .select('*')
      .eq('id', paymentId)
      .maybeSingle();

    if (payErr || !payRow) {
      return jsonResponse({ error: 'Payment record not found.' }, 404);
    }
    if (payRow.payment_method !== 'razorpay') {
      return jsonResponse({ error: 'Refunds apply only to Razorpay online payments.' }, 400);
    }
    if (!payRow.razorpay_payment_id) {
      return jsonResponse({ error: 'No gateway payment ID is attached to refund.' }, 409);
    }
    if (payRow.refund_status === 'processed' || payRow.payment_status === 'refunded') {
      return jsonResponse({ payment: payRow, alreadyRefunded: true });
    }
    if (!['captured', 'refund_pending'].includes(payRow.payment_status)) {
      return jsonResponse({ error: `Payment in status "${payRow.payment_status}" cannot be refunded.` }, 409);
    }

    if (payRow.booking_id) {
      const { data: booking } = await adminClient
        .from('bookings')
        .select('id, status')
        .eq('id', payRow.booking_id)
        .maybeSingle();

      if (booking && booking.status === 'Completed') {
        return jsonResponse({ error: 'Completed bookings cannot be refunded.' }, 409);
      }
      if (booking && booking.status !== 'Cancelled') {
        await adminClient
          .from('bookings')
          .update({ status: 'Cancelled' })
          .eq('id', booking.id);
      }
    }

    const authHeader = `Basic ${btoa(`${rzpCheck.keyId}:${rzpCheck.keySecret}`)}`;
    const rzpRes = await fetch(
      `https://api.razorpay.com/v1/payments/${encodeURIComponent(payRow.razorpay_payment_id)}/refund`,
      {
        method: 'POST',
        headers: {
          Authorization: authHeader,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          amount: payRow.amount_paise,
          notes: {
            payment_id: payRow.id,
            booking_id: payRow.booking_id || '',
            initiated_by: auth.profile.id,
            reason,
          },
        }),
      },
    );

    const rzpRefund = await rzpRes.json().catch(() => null);
    if (!rzpRes.ok || !rzpRefund?.id) {
      return jsonResponse({ error: rzpRefund?.error?.description || 'Razorpay refund request failed.' }, 502);
    }

    const isProcessed = rzpRefund.status === 'processed';
    const { data: updatedPay, error: updErr } = await adminClient
      .from('payments')
      .update({
        refund_reference: rzpRefund.id,
        refund_amount_paise: Number(rzpRefund.amount ?? payRow.amount_paise),
        refund_status: isProcessed ? 'processed' : 'initiated',
        payment_status: isProcessed ? 'refunded' : 'refund_pending',
        updated_at: new Date().toISOString(),
      })
      .eq('id', payRow.id)
      .select('*')
      .single();

    if (updErr) {
      return jsonResponse({ error: 'Refund issued but failed to update local payment record.' }, 500);
    }

    if (payRow.booking_id) {
      await adminClient
        .from('driver_earnings')
        .update({
          earning_status: 'voided',
          payout_status: 'cancelled',
          updated_at: new Date().toISOString(),
        })
        .eq('booking_id', payRow.booking_id)
        .neq('payout_status', 'completed');
    }

    return jsonResponse({ payment: updatedPay, refund: rzpRefund });
  } catch (err) {
    return jsonResponse({ error: err instanceof Error ? err.message : 'Refund initiation failed.' }, 500);
  }
});
