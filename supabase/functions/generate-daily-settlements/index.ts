// ============================================================================
// Edge Function: generate-daily-settlements (Admin Required)
// Aggregates completed + eligible paid bookings per driver for a settlement
// date, preventing duplicates via unique(booking_id) & unique(date, driver).
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import {
  appendFinancialAudit,
  CORS_HEADERS,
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

    const body = await req.json().catch(() => ({}));
    const rawDate = String(body?.settlementDate || '').trim();
    const settlementDate = /^\d{4}-\d{2}-\d{2}$/.test(rawDate)
      ? rawDate
      : new Date().toISOString().slice(0, 10);

    // 1. Fetch completed non-voided earnings not yet attached to any daily settlement item
    const { data: allEarnings, error: earnErr } = await adminClient
      .from('driver_earnings')
      .select('*')
      .neq('earning_status', 'voided');
    if (earnErr) {
      return jsonResponse({ error: earnErr.message }, 500);
    }

    const { data: existingItems } = await adminClient
      .from('driver_daily_settlement_items')
      .select('booking_id, earning_id');

    const settledBookingIds = new Set((existingItems || []).map((i) => String(i.booking_id)));
    const settledEarningIds = new Set((existingItems || []).map((i) => String(i.earning_id)));

    const eligibleEarnings = (allEarnings || []).filter((e) => {
      if (settledBookingIds.has(String(e.booking_id)) || settledEarningIds.has(String(e.id))) {
        return false;
      }
      // Cash jobs are eligible upon Completed ('cash_retained'); Razorpay jobs only when captured/payable/payout_pending/paid_out
      if (e.payment_method === 'razorpay' && e.earning_status === 'accrued_unpayable') {
        return false;
      }
      const createdDay = String(e.created_at || '').slice(0, 10);
      return createdDay <= settlementDate;
    });

    if (eligibleEarnings.length === 0) {
      return jsonResponse({
        settlementDate,
        generatedCount: 0,
        message: 'No unsettled completed eligible bookings found for this date.',
      });
    }

    const { data: transfers } = await adminClient
      .from('razorpay_transfers')
      .select('*');
    const transferByBooking = new Map((transfers || []).map((t) => [String(t.booking_id), t]));

    const byDriver = new Map<string, Array<Record<string, unknown>>>();
    for (const e of eligibleEarnings) {
      const did = String(e.driver_id);
      const list = byDriver.get(did) || [];
      list.push(e);
      byDriver.set(did, list);
    }

    const createdOrUpdated = [];
    for (const [driverId, list] of byDriver.entries()) {
      let totalFare = 0;
      let totalCommission = 0;
      let totalDriverShare = 0;
      let totalTransferred = 0;
      let totalPending = 0;
      let totalFailed = 0;
      let totalReversed = 0;

      const itemsPayload = [];
      for (const e of list) {
        const fare = Number(e.gross_service_amount_paise);
        const comm = Number(e.commission_amount_paise);
        const share = Number(e.net_driver_earning_paise);
        totalFare += fare;
        totalCommission += comm;
        totalDriverShare += share;

        let itemStatus: 'Pending' | 'Processing' | 'Paid' | 'Failed' | 'Reversed' = 'Pending';
        const trf = transferByBooking.get(String(e.booking_id));
        if (e.payment_method === 'cash') {
          itemStatus = 'Paid';
          totalTransferred += share;
        } else if (trf) {
          if (trf.transfer_status === 'reversed') {
            itemStatus = 'Reversed';
            totalReversed += share;
          } else if (trf.transfer_status === 'failed') {
            itemStatus = 'Failed';
            totalFailed += share;
          } else if (trf.transfer_status === 'processed' && trf.settlement_status === 'settled') {
            itemStatus = 'Paid';
            totalTransferred += share;
          } else if (['processing', 'processed'].includes(trf.transfer_status)) {
            itemStatus = 'Processing';
            totalPending += share;
          } else {
            itemStatus = 'Pending';
            totalPending += share;
          }
        } else if (e.payout_status === 'completed') {
          itemStatus = 'Paid';
          totalTransferred += share;
        } else {
          itemStatus = 'Pending';
          totalPending += share;
        }

        itemsPayload.push({
          booking_id: e.booking_id,
          earning_id: e.id,
          transfer_id: trf?.id || null,
          booking_fare_paise: fare,
          commission_paise: comm,
          driver_share_paise: share,
          item_status: itemStatus,
        });
      }

      const overallStatus = totalReversed > 0 && totalTransferred === 0
        ? 'Reversed'
        : totalFailed > 0
          ? 'Failed'
          : totalPending === 0 && totalTransferred === totalDriverShare
            ? 'Paid'
            : totalTransferred > 0 || itemsPayload.some((i) => i.item_status === 'Processing')
              ? 'Processing'
              : 'Pending';

      const { data: existingSettle } = await adminClient
        .from('driver_daily_settlements')
        .select('*')
        .eq('settlement_date', settlementDate)
        .eq('driver_id', driverId)
        .maybeSingle();

      const headerRow = existingSettle
        ? await adminClient
            .from('driver_daily_settlements')
            .update({
              total_completed_bookings: existingSettle.total_completed_bookings + itemsPayload.length,
              total_collected_fare_paise: existingSettle.total_collected_fare_paise + totalFare,
              platform_commission_paise: existingSettle.platform_commission_paise + totalCommission,
              driver_share_paise: existingSettle.driver_share_paise + totalDriverShare,
              transferred_paise: existingSettle.transferred_paise + totalTransferred,
              pending_settlement_paise: existingSettle.pending_settlement_paise + totalPending,
              failed_transfer_paise: existingSettle.failed_transfer_paise + totalFailed,
              reversed_paise: existingSettle.reversed_paise + totalReversed,
              settlement_status: overallStatus,
              updated_at: new Date().toISOString(),
            })
            .eq('id', existingSettle.id)
            .select('*')
            .single()
        : await adminClient
            .from('driver_daily_settlements')
            .insert({
              settlement_date: settlementDate,
              driver_id: driverId,
              total_completed_bookings: itemsPayload.length,
              total_collected_fare_paise: totalFare,
              platform_commission_paise: totalCommission,
              driver_share_paise: totalDriverShare,
              transferred_paise: totalTransferred,
              pending_settlement_paise: totalPending,
              failed_transfer_paise: totalFailed,
              reversed_paise: totalReversed,
              settlement_status: overallStatus,
              bank_settled_at: overallStatus === 'Paid' ? new Date().toISOString() : null,
              generated_by: auth.profile.id,
            })
            .select('*')
            .single();

      if (headerRow.data) {
        const rowsWithHeader = itemsPayload.map((item) => ({
          ...item,
          settlement_id: headerRow.data.id,
        }));
        await adminClient.from('driver_daily_settlement_items').insert(rowsWithHeader);
        createdOrUpdated.push(headerRow.data);
      }
    }

    await appendFinancialAudit(adminClient, {
      eventCategory: 'settlement',
      entityType: 'driver_daily_settlements',
      actorId: auth.profile.id,
      actorRole: auth.profile.role,
      summary: `Generated daily settlements for ${settlementDate} (${createdOrUpdated.length} driver batch(es))`,
      metadata: { settlementDate, driverBatches: createdOrUpdated.length },
    });

    return jsonResponse({
      settlementDate,
      generatedCount: createdOrUpdated.length,
      settlements: createdOrUpdated,
    });
  } catch (err) {
    return jsonResponse(
      { error: err instanceof Error ? err.message : 'Unable to generate daily settlements.' },
      500,
    );
  }
});
