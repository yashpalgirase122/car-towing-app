// ============================================================================
// Edge Function: sync-platform-settlements (Admin Only - TEST MODE ONLY)
// Queries the Platform Razorpay account's actual /v1/balance and /v1/settlements
// so the Admin Dashboard displays real confirmed Razorpay balance and settled
// 25% commission transfers without estimating received money.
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
      return jsonResponse(
        {
          available: false,
          balancePaise: null,
          reason: rzpCheck.reason,
          settlements: [],
        },
        200,
      );
    }

    const authHeader = `Basic ${btoa(`${rzpCheck.keyId}:${rzpCheck.keySecret}`)}`;

    // 1. Fetch actual Platform Razorpay balance when permitted by API key
    let balancePaise: number | null = null;
    let balanceNote: string | null = null;
    const balRes = await fetch('https://api.razorpay.com/v1/balance', {
      method: 'GET',
      headers: { Authorization: authHeader, Accept: 'application/json' },
    });
    if (balRes.ok) {
      const balJson = await balRes.json().catch(() => null);
      if (typeof balJson?.balance === 'number') {
        balancePaise = Math.max(0, Math.round(balJson.balance));
      }
    } else {
      balanceNote = `Razorpay /v1/balance returned HTTP ${balRes.status} (enable Balance API on key if needed).`;
    }

    // 2. Fetch recent Razorpay settlements to Platform bank account
    const stlRes = await fetch('https://api.razorpay.com/v1/settlements?count=25', {
      method: 'GET',
      headers: { Authorization: authHeader, Accept: 'application/json' },
    });
    const stlJson = await stlRes.json().catch(() => null);
    if (!stlRes.ok) {
      return jsonResponse({
        available: false,
        balancePaise,
        reason: stlJson?.error?.description || `Razorpay /v1/settlements returned HTTP ${stlRes.status}.`,
        settlements: [],
      }, 502);
    }

    const items = Array.isArray(stlJson?.items) ? stlJson.items : [];
    for (const item of items) {
      const stlId = String(item?.id || '').trim();
      if (!stlId) continue;
      const rawStatus = String(item?.status || 'created').toLowerCase();
      const status = ['created', 'processed', 'failed'].includes(rawStatus) ? rawStatus : 'created';
      await adminClient
        .from('platform_settlements')
        .upsert(
          {
            razorpay_settlement_id: stlId,
            amount_paise: Math.max(0, Math.round(Number(item?.amount ?? 0))),
            fees_paise: Math.max(0, Math.round(Number(item?.fees ?? 0))),
            tax_paise: Math.max(0, Math.round(Number(item?.tax ?? 0))),
            settlement_status: status,
            utr: item?.utr ? String(item.utr) : null,
            settled_at: typeof item?.created_at === 'number'
              ? new Date(item.created_at * 1000).toISOString()
              : null,
            updated_at: new Date().toISOString(),
          },
          { onConflict: 'razorpay_settlement_id' },
        );
    }

    const { data: latestSettlements } = await adminClient
      .from('platform_settlements')
      .select('*')
      .order('settled_at', { ascending: false })
      .limit(50);

    await appendFinancialAudit(adminClient, {
      eventCategory: 'platform_settlement',
      entityType: 'platform_settlements',
      actorId: auth.profile.id,
      actorRole: auth.profile.role,
      summary: `Synced ${items.length} Razorpay platform settlements & balance check.`,
      metadata: { balancePaise, count: items.length },
    });

    return jsonResponse({
      available: true,
      balancePaise,
      balanceNote,
      settlements: latestSettlements || [],
    });
  } catch (err) {
    return jsonResponse(
      { error: err instanceof Error ? err.message : 'Platform settlement sync failed.' },
      500,
    );
  }
});
