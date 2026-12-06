// ============================================================================
// Edge Function: razorpay-webhook (TEST MODE ONLY)
// Verifies x-razorpay-signature via RAZORPAY_WEBHOOK_SECRET, deduplicates via
// payment_webhook_events.provider_event_id, and idempotently reconciles
// payment.captured / order.paid / payment.failed / refund.processed.
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import { sha256Hex, verifyRazorpayWebhookSignature } from '../_shared/pricing-core.ts';
import {
  CORS_HEADERS,
  finalizeBookingFromQuote,
  getRazorpayTestEnv,
  getServiceSupabaseClient,
  jsonResponse,
} from '../_shared/supabase-edge.ts';

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS_HEADERS });
  }
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed.' }, 405);
  }

  try {
    const rzpCheck = getRazorpayTestEnv(true);
    if (!rzpCheck.configured) {
      return jsonResponse({ error: 'Webhook configuration invalid.' }, 503);
    }

    const rawBody = await req.text();
    const signatureHeader = req.headers.get('x-razorpay-signature') || '';
    const eventIdHeader = req.headers.get('x-razorpay-event-id') || '';

    const sigOk = await verifyRazorpayWebhookSignature({
      rawBody,
      signatureHeader,
      webhookSecret: rzpCheck.webhookSecret,
    });
    if (!sigOk) {
      return jsonResponse({ error: 'Invalid webhook signature.' }, 401);
    }

    const payload = JSON.parse(rawBody);
    const eventType = String(payload?.event || '').trim();
    const paymentEntity = payload?.payload?.payment?.entity || null;
    const orderEntity = payload?.payload?.order?.entity || null;
    const refundEntity = payload?.payload?.refund?.entity || null;

    const orderId = String(
      paymentEntity?.order_id || orderEntity?.id || refundEntity?.order_id || '',
    ).trim();
    const rzpPaymentId = String(
      paymentEntity?.id || refundEntity?.payment_id || '',
    ).trim();

    const payloadHash = await sha256Hex(rawBody);
    const providerEventId = eventIdHeader.trim() || `${eventType}:${rzpPaymentId || orderId}:${payloadHash.slice(0, 24)}`;

    const adminClient = getServiceSupabaseClient();

    // Insert unique event ID first for strict webhook idempotency
    const { error: dedupeErr } = await adminClient
      .from('payment_webhook_events')
      .insert({
        provider: 'razorpay',
        provider_event_id: providerEventId,
        event_type: eventType,
        razorpay_order_id: orderId || null,
        razorpay_payment_id: rzpPaymentId || null,
        payload_hash: payloadHash,
      });

    if (dedupeErr) {
      if (dedupeErr.code === '23505') {
        return jsonResponse({ ok: true, duplicate: true, eventId: providerEventId });
      }
      return jsonResponse({ error: 'Unable to log webhook event.' }, 500);
    }

    // Locate payment row via razorpay_order_id or razorpay_payment_id
    let payRow = null;
    if (orderId) {
      const { data } = await adminClient.from('payments').select('*').eq('razorpay_order_id', orderId).maybeSingle();
      payRow = data;
    }
    if (!payRow && rzpPaymentId) {
      const { data } = await adminClient.from('payments').select('*').eq('razorpay_payment_id', rzpPaymentId).maybeSingle();
      payRow = data;
    }
    if (!payRow) {
      return jsonResponse({ ok: true, ignored: true, reason: 'No matching local payment record.' });
    }

    if (eventType === 'payment.captured' || eventType === 'order.paid') {
      const paidAmount = Number(paymentEntity?.amount || orderEntity?.amount_paid || payRow.amount_paise);
      if (paidAmount !== Number(payRow.amount_paise)) {
        return jsonResponse({ ok: true, flagged: 'amount_mismatch' });
      }

      if (payRow.payment_status !== 'captured' || !payRow.razorpay_signature_verified || !payRow.razorpay_payment_id) {
        await adminClient
          .from('payments')
          .update({
            razorpay_payment_id: rzpPaymentId || payRow.razorpay_payment_id,
            razorpay_signature_verified: true,
            payment_status: 'captured',
            failure_reason: null,
            updated_at: new Date().toISOString(),
          })
          .eq('id', payRow.id)
          .in('payment_status', ['created', 'authorized', 'failed', 'captured']);
      }

      const { data: quoteRow } = await adminClient
        .from('booking_price_quotes')
        .select('*')
        .eq('id', payRow.quote_id)
        .maybeSingle();

      if (quoteRow) {
        await finalizeBookingFromQuote(adminClient, quoteRow, payRow.id);
      }
      return jsonResponse({ ok: true, reconciled: eventType });
    }

    if (eventType === 'payment.failed') {
      if (['created', 'authorized'].includes(payRow.payment_status)) {
        await adminClient
          .from('payments')
          .update({
            razorpay_payment_id: rzpPaymentId || payRow.razorpay_payment_id,
            payment_status: 'failed',
            failure_reason: String(paymentEntity?.error_description || paymentEntity?.error_reason || 'Payment failed.'),
            updated_at: new Date().toISOString(),
          })
          .eq('id', payRow.id)
          .in('payment_status', ['created', 'authorized']);
      }
      return jsonResponse({ ok: true, reconciled: 'payment.failed' });
    }

    if (eventType === 'refund.created' || eventType === 'refund.processed' || eventType === 'payment.refunded') {
      const refundId = String(refundEntity?.id || '').trim() || null;
      const refundAmt = Math.round(Number(refundEntity?.amount ?? payRow.amount_paise));
      const fullRefund = refundAmt >= Number(payRow.amount_paise);
      const nextPayStatus = eventType === 'refund.created' && !fullRefund
        ? 'refund_pending'
        : fullRefund
          ? 'refunded'
          : 'partially_refunded';

      await adminClient
        .from('payments')
        .update({
          refund_reference: refundId || payRow.refund_reference,
          refund_amount_paise: Math.min(Math.max(refundAmt, 0), Number(payRow.amount_paise)),
          refund_status: eventType === 'refund.created' ? 'initiated' : 'processed',
          payment_status: nextPayStatus,
          updated_at: new Date().toISOString(),
        })
        .eq('id', payRow.id);

      return jsonResponse({ ok: true, reconciled: eventType });
    }

    if (eventType === 'refund.failed') {
      await adminClient
        .from('payments')
        .update({
          refund_status: 'failed',
          updated_at: new Date().toISOString(),
        })
        .eq('id', payRow.id);
      return jsonResponse({ ok: true, reconciled: 'refund.failed' });
    }

    return jsonResponse({ ok: true, unhandledEvent: eventType });
  } catch (err) {
    return jsonResponse({ error: err instanceof Error ? err.message : 'Webhook processing failed.' }, 500);
  }
});
