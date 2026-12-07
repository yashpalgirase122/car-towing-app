// ============================================================================
// Edge Function: initiate-razorpay-refund (TEST MODE ONLY, Admin Required)
// Initiates an idempotent full or partial refund for a verified captured
// Razorpay payment, reverses Route split transfers if processed, and reconciles
// platform commission & driver earnings cleanly.
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import {
  appendFinancialAudit,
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
    const requestedAmountPaise = body?.amountPaise != null ? Math.round(Number(body.amountPaise)) : null;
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
    if (!['captured', 'refund_pending', 'partially_refunded'].includes(payRow.payment_status)) {
      return jsonResponse({ error: `Payment in status "${payRow.payment_status}" cannot be refunded.` }, 409);
    }

    const remainingRefundable = Number(payRow.amount_paise) - Number(payRow.refund_amount_paise || 0);
    const refundAmountPaise = requestedAmountPaise == null
      ? remainingRefundable
      : Math.min(Math.max(100, requestedAmountPaise), remainingRefundable);

    if (refundAmountPaise <= 0) {
      return jsonResponse({ error: 'No remaining refundable amount for this payment.' }, 409);
    }
    const isFullRefund = (Number(payRow.refund_amount_paise || 0) + refundAmountPaise) >= Number(payRow.amount_paise);

    if (payRow.booking_id && isFullRefund) {
      const { data: booking } = await adminClient
        .from('bookings')
        .select('id, status')
        .eq('id', payRow.booking_id)
        .maybeSingle();

      if (booking && booking.status === 'Completed') {
        return jsonResponse({ error: 'Full refund on Completed bookings requires partial dispute adjustment or explicit voiding.' }, 409);
      }
      if (booking && booking.status !== 'Cancelled') {
        await adminClient
          .from('bookings')
          .update({ status: 'Cancelled' })
          .eq('id', booking.id);
      }
    }

    const authHeader = `Basic ${btoa(`${rzpCheck.keyId}:${rzpCheck.keySecret}`)}`;

    // 1. Reverse Razorpay Route transfer if already processed
    let reversalRef: string | null = null;
    let reversalStatus: 'none' | 'initiated' | 'processed' | 'failed' = 'none';
    const { data: trfRow } = await adminClient
      .from('razorpay_transfers')
      .select('*')
      .eq('payment_id', payRow.id)
      .in('transfer_status', ['processing', 'processed'])
      .maybeSingle();

    if (trfRow?.razorpay_transfer_id) {
      const proportionalReversal = isFullRefund
        ? Number(trfRow.transfer_amount_paise) - Number(trfRow.reversed_amount_paise || 0)
        : Math.floor((Number(trfRow.transfer_amount_paise) * refundAmountPaise) / Number(payRow.amount_paise));
      if (proportionalReversal > 0) {
        const revRes = await fetch(
          `https://api.razorpay.com/v1/transfers/${encodeURIComponent(trfRow.razorpay_transfer_id)}/reversals`,
          {
            method: 'POST',
            headers: { Authorization: authHeader, 'Content-Type': 'application/json' },
            body: JSON.stringify({
              amount: proportionalReversal,
              notes: { payment_id: payRow.id, reason },
            }),
          },
        );
        const revJson = await revRes.json().catch(() => null);
        if (revRes.ok && revJson?.id) {
          reversalRef = String(revJson.id);
          reversalStatus = 'processed';
          await adminClient
            .from('razorpay_transfers')
            .update({
              transfer_status: 'reversed',
              reversed_amount_paise: Number(trfRow.reversed_amount_paise || 0) + proportionalReversal,
              reversal_reference: reversalRef,
              updated_at: new Date().toISOString(),
            })
            .eq('id', trfRow.id);
        } else {
          reversalStatus = 'failed';
        }
      }
    }

    // 2. Execute Razorpay Refund API (full or partial)
    const rzpRes = await fetch(
      `https://api.razorpay.com/v1/payments/${encodeURIComponent(payRow.razorpay_payment_id)}/refund`,
      {
        method: 'POST',
        headers: {
          Authorization: authHeader,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          amount: refundAmountPaise,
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
    const totalRefunded = Number(payRow.refund_amount_paise || 0) + Number(rzpRefund.amount ?? refundAmountPaise);
    const nextPaymentStatus = !isProcessed
      ? 'refund_pending'
      : isFullRefund
        ? 'refunded'
        : 'partially_refunded';

    const { data: updatedPay, error: updErr } = await adminClient
      .from('payments')
      .update({
        refund_reference: rzpRefund.id,
        refund_amount_paise: Math.min(totalRefunded, Number(payRow.amount_paise)),
        refund_status: isProcessed ? 'processed' : 'initiated',
        payment_status: nextPaymentStatus,
        transfer_reversal_status: reversalStatus,
        updated_at: new Date().toISOString(),
      })
      .eq('id', payRow.id)
      .select('*')
      .single();

    if (updErr) {
      return jsonResponse({ error: 'Refund issued but failed to update local payment record.' }, 500);
    }

    if (payRow.booking_id && isFullRefund) {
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

    await appendFinancialAudit(adminClient, {
      eventCategory: 'refund',
      entityType: 'payments',
      entityId: payRow.id,
      actorId: auth.profile.id,
      actorRole: auth.profile.role,
      summary: `Refund ${rzpRefund.id} (${refundAmountPaise} paise, ${nextPaymentStatus}); transfer reversal=${reversalStatus}`,
      metadata: { refundId: rzpRefund.id, refundAmountPaise, reversalRef, reversalStatus },
    });

    return jsonResponse({ payment: updatedPay, refund: rzpRefund, transferReversalRef: reversalRef });
  } catch (err) {
    return jsonResponse({ error: err instanceof Error ? err.message : 'Refund initiation failed.' }, 500);
  }
});
