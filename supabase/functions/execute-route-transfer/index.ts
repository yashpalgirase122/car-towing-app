// ============================================================================
// Edge Function: execute-route-transfer (TEST MODE ONLY, Admin Required)
// Executes idempotent Razorpay Route 75% split transfers for eligible captured
// Razorpay payments to a verified driver's activated Linked Account.
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import { dispatchDriverPayoutPush } from '../_shared/fcm-v1.ts';
import {
  appendFinancialAudit,
  CORS_HEADERS,
  getRazorpayTestEnv,
  getServiceSupabaseClient,
  isRouteEnvEnabled,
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
    if (!rzpCheck.configured || !isRouteEnvEnabled()) {
      return jsonResponse(
        {
          error: !rzpCheck.configured
            ? rzpCheck.reason
            : 'Razorpay Route (RAZORPAY_ROUTE_ENABLED=true) is not activated for this project.',
          code: 'ROUTE_NOT_CONFIGURED',
        },
        503,
      );
    }

    const { data: settings } = await adminClient
      .from('platform_settings')
      .select('razorpay_route_enabled, commission_percent')
      .eq('id', true)
      .maybeSingle();

    if (!settings?.razorpay_route_enabled) {
      return jsonResponse({ error: 'Razorpay Route transfers are disabled in Platform Settings.' }, 400);
    }

    const body = await req.json().catch(() => ({}));
    const bookingId = String(body?.bookingId || '').trim();
    if (!bookingId) {
      return jsonResponse({ error: 'bookingId is required.' }, 400);
    }

    const { data: booking } = await adminClient
      .from('bookings')
      .select('id, booking_code, driver_id, status')
      .eq('id', bookingId)
      .maybeSingle();

    if (!booking || !booking.driver_id) {
      return jsonResponse({ error: 'Booking not found or no driver is assigned.' }, 404);
    }
    if (booking.status !== 'Completed') {
      return jsonResponse({ error: 'Split transfer requires the booking to be Completed.' }, 409);
    }

    const { data: payment } = await adminClient
      .from('payments')
      .select('*')
      .eq('booking_id', booking.id)
      .maybeSingle();

    if (!payment || payment.payment_method !== 'razorpay') {
      return jsonResponse({ error: 'Only Razorpay online bookings support Route split transfers.' }, 400);
    }
    if (payment.payment_status !== 'captured' || !payment.razorpay_signature_verified || !payment.razorpay_payment_id) {
      return jsonResponse({ error: 'Payment must be verified and captured before executing Route transfer.' }, 409);
    }
    if (payment.refund_status !== 'none') {
      return jsonResponse({ error: 'Refunded payments are not eligible for driver split transfer.' }, 409);
    }

    const { data: earning } = await adminClient
      .from('driver_earnings')
      .select('*')
      .eq('booking_id', booking.id)
      .maybeSingle();

    if (!earning || earning.earning_status === 'voided' || Number(earning.net_driver_earning_paise) <= 0) {
      return jsonResponse({ error: 'Eligible driver earnings record is missing or voided.' }, 409);
    }

    const { data: payoutAcc } = await adminClient
      .from('driver_payout_accounts')
      .select('*')
      .eq('driver_id', booking.driver_id)
      .maybeSingle();

    if (!payoutAcc || !payoutAcc.payouts_enabled || payoutAcc.kyc_status !== 'activated' || !payoutAcc.razorpay_linked_account_id) {
      return jsonResponse(
        { error: 'Driver does not have an activated Razorpay Route Linked Account.', code: 'LINKED_ACCOUNT_NOT_READY' },
        409,
      );
    }

    const idempotencyKey = `trf_${payment.id}_${booking.driver_id}`;
    const { data: existingTrf } = await adminClient
      .from('razorpay_transfers')
      .select('*')
      .eq('idempotency_key', idempotencyKey)
      .maybeSingle();

    if (existingTrf && ['processing', 'processed'].includes(existingTrf.transfer_status)) {
      return jsonResponse({ transfer: existingTrf, idempotentReplay: true });
    }

    // Never deduct Razorpay gateway fees from driver's agreed 75% share
    const transferAmountPaise = Number(earning.net_driver_earning_paise);
    const commissionPaise = Number(earning.commission_amount_paise);
    const grossPaise = Number(earning.gross_service_amount_paise);

    const authHeader = `Basic ${btoa(`${rzpCheck.keyId}:${rzpCheck.keySecret}`)}`;
    const rzpRes = await fetch(
      `https://api.razorpay.com/v1/payments/${encodeURIComponent(payment.razorpay_payment_id)}/transfers`,
      {
        method: 'POST',
        headers: {
          Authorization: authHeader,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          transfers: [
            {
              account: payoutAcc.razorpay_linked_account_id,
              amount: transferAmountPaise,
              currency: 'INR',
              notes: {
                booking_id: booking.id,
                booking_code: booking.booking_code,
                payment_id: payment.id,
                driver_id: booking.driver_id,
                idempotency_key: idempotencyKey,
              },
              linked_account_notes: ['booking_code'],
              on_hold: false,
            },
          ],
        }),
      },
    );

    const rzpJson = await rzpRes.json().catch(() => null);
    const firstItem = Array.isArray(rzpJson?.items) ? rzpJson.items[0] : null;

    if (!rzpRes.ok || !firstItem?.id) {
      const failMsg = rzpJson?.error?.description || `Razorpay Route transfer failed (HTTP ${rzpRes.status}).`;
      const failPayload = {
        booking_id: booking.id,
        payment_id: payment.id,
        driver_id: booking.driver_id,
        driver_payout_account_id: payoutAcc.id,
        earning_id: earning.id,
        razorpay_payment_id: payment.razorpay_payment_id,
        razorpay_linked_account_id: payoutAcc.razorpay_linked_account_id,
        idempotency_key: idempotencyKey,
        gross_amount_paise: grossPaise,
        platform_commission_paise: commissionPaise,
        transfer_amount_paise: transferAmountPaise,
        transfer_status: 'failed',
        settlement_status: 'failed',
        failure_reason: failMsg,
        attempt_count: (existingTrf?.attempt_count || 0) + (existingTrf ? 1 : 0),
        initiated_by: auth.profile.id,
        updated_at: new Date().toISOString(),
      };

      const { data: failedRow } = existingTrf
        ? await adminClient.from('razorpay_transfers').update(failPayload).eq('id', existingTrf.id).select('*').single()
        : await adminClient.from('razorpay_transfers').insert(failPayload).select('*').single();

      await appendFinancialAudit(adminClient, {
        eventCategory: 'transfer',
        entityType: 'razorpay_transfers',
        entityId: failedRow?.id,
        actorId: auth.profile.id,
        actorRole: auth.profile.role,
        summary: `Route transfer failed for ${booking.booking_code}: ${failMsg}`,
      });

      try {
        await dispatchDriverPayoutPush(adminClient, {
          bookingId: booking.id,
          driverId: booking.driver_id,
          amountPaise: transferAmountPaise,
          status: 'failed',
          bookingCode: booking.booking_code,
          reason: failMsg,
        });
      } catch {
        // Notification errors must not fail HTTP response
      }

      return jsonResponse({ error: failMsg, transfer: failedRow }, 502);
    }

    const rzpStatus = String(firstItem.status || 'created').toLowerCase();
    const mappedStatus = rzpStatus === 'processed'
      ? 'processed'
      : rzpStatus === 'failed'
        ? 'failed'
        : 'processing';
    const mappedSettlement = String(firstItem.settlement_status || 'pending').toLowerCase() === 'settled'
      ? 'settled'
      : 'pending';

    const successPayload = {
      booking_id: booking.id,
      payment_id: payment.id,
      driver_id: booking.driver_id,
      driver_payout_account_id: payoutAcc.id,
      earning_id: earning.id,
      razorpay_payment_id: payment.razorpay_payment_id,
      razorpay_linked_account_id: payoutAcc.razorpay_linked_account_id,
      razorpay_transfer_id: String(firstItem.id),
      idempotency_key: idempotencyKey,
      gross_amount_paise: grossPaise,
      platform_commission_paise: commissionPaise,
      transfer_amount_paise: transferAmountPaise,
      transfer_status: mappedStatus,
      settlement_status: mappedSettlement,
      razorpay_settlement_id: firstItem.recipient_settlement_id || null,
      failure_reason: null,
      attempt_count: existingTrf ? (existingTrf.attempt_count || 1) + 1 : 1,
      initiated_by: auth.profile.id,
      updated_at: new Date().toISOString(),
    };

    const { data: savedTransfer } = existingTrf
      ? await adminClient.from('razorpay_transfers').update(successPayload).eq('id', existingTrf.id).select('*').single()
      : await adminClient.from('razorpay_transfers').insert(successPayload).select('*').single();

    await appendFinancialAudit(adminClient, {
      eventCategory: 'transfer',
      entityType: 'razorpay_transfers',
      entityId: savedTransfer?.id,
      actorId: auth.profile.id,
      actorRole: auth.profile.role,
      summary: `Initiated Route transfer ${firstItem.id} (${mappedStatus}) for ${booking.booking_code}`,
      metadata: { transferId: firstItem.id, transferAmountPaise, commissionPaise },
    });

    try {
      await dispatchDriverPayoutPush(adminClient, {
        bookingId: booking.id,
        driverId: booking.driver_id,
        amountPaise: transferAmountPaise,
        status: mappedSettlement === 'settled' ? 'completed' : 'initiated',
        bookingCode: booking.booking_code,
      });
    } catch {
      // Notification errors must not fail transfer response
    }

    return jsonResponse({ transfer: savedTransfer });
  } catch (err) {
    return jsonResponse({ error: err instanceof Error ? err.message : 'Unable to execute Route transfer.' }, 500);
  }
});
