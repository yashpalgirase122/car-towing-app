// ============================================================================
// Edge Function: razorpay-webhook (TEST MODE ONLY)
// Verifies x-razorpay-signature via RAZORPAY_WEBHOOK_SECRET, deduplicates via
// payment_webhook_events.provider_event_id, and idempotently reconciles:
//   - payment.captured / order.paid / payment.failed
//   - refund.created / refund.processed / refund.failed / payment.refunded
//   - transfer.processed / transfer.settled / transfer.failed / transfer.reversed
//   - account.activated / account.needs_clarification / account.suspended
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import { dispatchDriverPayoutPush } from '../_shared/fcm-v1.ts';
import { sha256Hex, verifyRazorpayWebhookSignature } from '../_shared/pricing-core.ts';
import {
  appendFinancialAudit,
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
    const transferEntity = payload?.payload?.transfer?.entity || null;
    const accountEntity = payload?.payload?.account?.entity || null;
    const settlementEntity = payload?.payload?.settlement?.entity || null;

    const orderId = String(
      paymentEntity?.order_id || orderEntity?.id || refundEntity?.order_id || '',
    ).trim();
    const rzpPaymentId = String(
      paymentEntity?.id || refundEntity?.payment_id || transferEntity?.source || '',
    ).trim();
    const rzpTransferId = String(transferEntity?.id || '').trim();
    const rzpAccountId = String(accountEntity?.id || '').trim();
    const rzpSettlementId = String(settlementEntity?.id || '').trim();

    const payloadHash = await sha256Hex(rawBody);
    const providerEventId = eventIdHeader.trim() || `${eventType}:${rzpSettlementId || rzpTransferId || rzpAccountId || rzpPaymentId || orderId}:${payloadHash.slice(0, 24)}`;

    const adminClient = getServiceSupabaseClient();

    // Strict webhook idempotency via unique provider_event_id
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

    // 1. Platform Razorpay Settlement lifecycle webhook (25% commission settled to Platform bank)
    if (eventType.startsWith('settlement.') && rzpSettlementId) {
      const rawStatus = String(settlementEntity?.status || (eventType === 'settlement.processed' ? 'processed' : 'created')).toLowerCase();
      const status = ['created', 'processed', 'failed'].includes(rawStatus) ? rawStatus : 'created';
      await adminClient
        .from('platform_settlements')
        .upsert(
          {
            razorpay_settlement_id: rzpSettlementId,
            amount_paise: Math.max(0, Math.round(Number(settlementEntity?.amount ?? 0))),
            fees_paise: Math.max(0, Math.round(Number(settlementEntity?.fees ?? 0))),
            tax_paise: Math.max(0, Math.round(Number(settlementEntity?.tax ?? 0))),
            settlement_status: status,
            utr: settlementEntity?.utr ? String(settlementEntity.utr) : null,
            settled_at: typeof settlementEntity?.created_at === 'number'
              ? new Date(settlementEntity.created_at * 1000).toISOString()
              : new Date().toISOString(),
            updated_at: new Date().toISOString(),
          },
          { onConflict: 'razorpay_settlement_id' },
        );
      await appendFinancialAudit(adminClient, {
        eventCategory: 'platform_settlement',
        entityType: 'platform_settlements',
        summary: `Webhook ${eventType} for settlement ${rzpSettlementId} (${status})`,
        metadata: { rzpSettlementId, status, utr: settlementEntity?.utr || null },
      });
      return jsonResponse({ ok: true, reconciled: eventType });
    }

    // 2. Razorpay Route Linked Account lifecycle webhooks
    if (eventType.startsWith('account.') && rzpAccountId) {
      const nextStatus = eventType === 'account.activated'
        ? 'activated'
        : eventType === 'account.suspended'
          ? 'suspended'
          : eventType === 'account.needs_clarification'
            ? 'needs_clarification'
            : 'under_review';
      await adminClient
        .from('driver_payout_accounts')
        .update({
          kyc_status: nextStatus,
          bank_verification_status:
            nextStatus === 'activated'
              ? 'verified'
              : nextStatus === 'suspended'
                ? 'failed'
                : 'pending',
          payouts_enabled: nextStatus === 'activated',
          updated_at: new Date().toISOString(),
        })
        .eq('razorpay_linked_account_id', rzpAccountId);
      await appendFinancialAudit(adminClient, {
        eventCategory: 'linked_account',
        entityType: 'driver_payout_accounts',
        summary: `Webhook ${eventType} for ${rzpAccountId}`,
        metadata: { eventType, rzpAccountId },
      });
      return jsonResponse({ ok: true, reconciled: eventType });
    }

    // 2. Razorpay Route Transfer lifecycle webhooks
    if (eventType.startsWith('transfer.') && rzpTransferId) {
      const { data: trfRow } = await adminClient
        .from('razorpay_transfers')
        .select('*')
        .eq('razorpay_transfer_id', rzpTransferId)
        .maybeSingle();
      if (!trfRow) {
        return jsonResponse({ ok: true, ignored: true, reason: 'Unknown transfer ID.' });
      }

      if (eventType === 'transfer.processed' || eventType === 'transfer.settled') {
        const isSettled = eventType === 'transfer.settled' ||
          String(transferEntity?.settlement_status || '').toLowerCase() === 'settled';
        await adminClient
          .from('razorpay_transfers')
          .update({
            transfer_status: 'processed',
            settlement_status: isSettled ? 'settled' : trfRow.settlement_status,
            razorpay_settlement_id: transferEntity?.recipient_settlement_id || trfRow.razorpay_settlement_id,
            settled_at: isSettled ? (trfRow.settled_at || new Date().toISOString()) : trfRow.settled_at,
            failure_reason: null,
            updated_at: new Date().toISOString(),
          })
          .eq('id', trfRow.id);
        try {
          await dispatchDriverPayoutPush(adminClient, {
            bookingId: String(trfRow.booking_id),
            driverId: String(trfRow.driver_id),
            amountPaise: Number(trfRow.transfer_amount_paise),
            status: isSettled ? 'completed' : 'initiated',
          });
        } catch {
          // Best-effort payout push
        }
      } else if (eventType === 'transfer.failed') {
        const failReason = String(transferEntity?.error?.description || 'Razorpay transfer failed.');
        await adminClient
          .from('razorpay_transfers')
          .update({
            transfer_status: 'failed',
            settlement_status: 'failed',
            failure_reason: failReason,
            updated_at: new Date().toISOString(),
          })
          .eq('id', trfRow.id);
        try {
          await dispatchDriverPayoutPush(adminClient, {
            bookingId: String(trfRow.booking_id),
            driverId: String(trfRow.driver_id),
            amountPaise: Number(trfRow.transfer_amount_paise),
            status: 'failed',
            reason: failReason,
          });
        } catch {
          // Best-effort payout push
        }
      } else if (eventType === 'transfer.reversed') {
        const revAmt = Math.min(
          Math.max(0, Math.round(Number(transferEntity?.amount_reversed ?? trfRow.transfer_amount_paise))),
          Number(trfRow.transfer_amount_paise),
        );
        await adminClient
          .from('razorpay_transfers')
          .update({
            transfer_status: 'reversed',
            reversed_amount_paise: revAmt,
            updated_at: new Date().toISOString(),
          })
          .eq('id', trfRow.id);
      }
      await appendFinancialAudit(adminClient, {
        eventCategory: 'transfer',
        entityType: 'razorpay_transfers',
        entityId: trfRow.id,
        summary: `Webhook ${eventType} reconciled for transfer ${rzpTransferId}`,
      });
      return jsonResponse({ ok: true, reconciled: eventType });
    }

    // 3. Payment & Refund webhooks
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
      const feePaise = Math.max(0, Math.round(Number(paymentEntity?.fee ?? payRow.gateway_fee_paise ?? 0)));
      const taxPaise = Math.max(0, Math.round(Number(paymentEntity?.tax ?? payRow.gateway_tax_paise ?? 0)));

      if (payRow.payment_status !== 'captured' || !payRow.razorpay_signature_verified || !payRow.razorpay_payment_id) {
        await adminClient
          .from('payments')
          .update({
            razorpay_payment_id: rzpPaymentId || payRow.razorpay_payment_id,
            razorpay_signature_verified: true,
            payment_status: 'captured',
            gateway_fee_paise: feePaise,
            gateway_tax_paise: taxPaise,
            net_gateway_settlement_paise: Number(payRow.amount_paise) - feePaise,
            razorpay_payment_method: paymentEntity?.method ? String(paymentEntity.method) : payRow.razorpay_payment_method,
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
