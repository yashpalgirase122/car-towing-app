// ============================================================================
// Edge Function: driver-identity-kyc
// Compliant Aadhaar-based Identity Verification orchestrator.
// UIDAI & Data-Protection Rules Enforced:
//   - NEVER collects, accepts, logs, or stores 12-digit Aadhaar numbers,
//     Aadhaar OTPs, or biometric payloads on CAR TOWING APP servers.
//   - Uses an authorized hosted DigiLocker / UIDAI KYC provider when configured
//     (KYC_PROVIDER_HOSTED_URL + KYC_PROVIDER_API_KEY).
//   - Never fakes "verified" status when no KYC provider is activated.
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
    const auth = await requireAuthenticatedProfile(req, adminClient, ['driver', 'admin']);
    if ('error' in auth) return auth.error;

    const body = await req.json().catch(() => ({}));

    // Hard compliance guard: refuse any direct Aadhaar number, OTP, or biometric submission.
    if (
      body?.aadhaarNumber !== undefined ||
      body?.aadhaar_number !== undefined ||
      body?.aadhaarOtp !== undefined ||
      body?.aadhaar_otp !== undefined ||
      body?.biometric !== undefined
    ) {
      return jsonResponse(
        {
          error:
            'Direct Aadhaar numbers, OTPs, and biometric data are never accepted or stored by CAR TOWING APP. Use the authorized hosted KYC flow only.',
        },
        400,
      );
    }

    const action = String(body?.action || 'status').trim();
    let driverId = String(body?.driverId || '').trim();
    if (auth.profile.role === 'driver') {
      const { data: drvRow } = await adminClient
        .from('drivers')
        .select('id')
        .eq('user_id', auth.profile.id)
        .maybeSingle();
      if (!drvRow) {
        return jsonResponse({ error: 'Driver profile not found.' }, 404);
      }
      driverId = drvRow.id;
    } else if (!driverId) {
      return jsonResponse({ error: 'driverId is required.' }, 400);
    }

    const providerName = (Deno.env.get('KYC_PROVIDER_NAME') || 'authorized_aadhaar_kyc').trim();
    const providerHostedBaseUrl = (Deno.env.get('KYC_PROVIDER_HOSTED_URL') || '').trim();
    const providerApiKey = (Deno.env.get('KYC_PROVIDER_API_KEY') || '').trim();
    const providerConfigured = Boolean(providerHostedBaseUrl && providerApiKey);

    const kycCapability = {
      providerConfigured,
      providerName,
      reason: providerConfigured
        ? null
        : 'Authorized Aadhaar/DigiLocker KYC provider credentials (KYC_PROVIDER_HOSTED_URL & KYC_PROVIDER_API_KEY) are not configured on Supabase Edge Secrets yet.',
    };

    if (action === 'status') {
      const { data: record } = await adminClient
        .from('driver_kyc_verifications')
        .select('*')
        .eq('driver_id', driverId)
        .maybeSingle();
      return jsonResponse({ kycCapability, kycVerification: record || null });
    }

    if (action === 'record_consent' || action === 'start_kyc') {
      const consentAccepted = Boolean(body?.consentAccepted);
      if (!consentAccepted) {
        return jsonResponse({ error: 'Explicit identity verification consent is required.' }, 400);
      }

      const nowIso = new Date().toISOString();
      const { data: existing } = await adminClient
        .from('driver_kyc_verifications')
        .select('*')
        .eq('driver_id', driverId)
        .maybeSingle();

      // When no external hosted KYC provider is active, save consent safely with honest status 'not_started' (never fake 'verified').
      if (!providerConfigured || action === 'record_consent') {
        const nextStatus = existing?.verification_status === 'verified' ? 'verified' : 'not_started';
        const { data: saved, error: saveErr } = await adminClient
          .from('driver_kyc_verifications')
          .upsert(
            {
              driver_id: driverId,
              provider: providerName,
              verification_status: nextStatus,
              consent_accepted: true,
              consent_at: existing?.consent_at || nowIso,
              failure_reason: !providerConfigured ? kycCapability.reason : null,
              updated_at: nowIso,
            },
            { onConflict: 'driver_id' },
          )
          .select('*')
          .single();
        if (saveErr || !saved) {
          return jsonResponse({ error: saveErr?.message || 'Unable to save consent.' }, 500);
        }
        await appendFinancialAudit(adminClient, {
          eventCategory: 'kyc',
          entityType: 'driver_kyc_verifications',
          entityId: saved.id,
          actorId: auth.profile.id,
          actorRole: auth.profile.role,
          summary: providerConfigured
            ? 'Recorded identity verification consent.'
            : 'Recorded identity consent; authorized Aadhaar KYC provider activation pending.',
        });
        return jsonResponse({
          kycCapability,
          kycVerification: saved,
          hostedKycUrl: null,
        });
      }

      // Authorized Hosted KYC Provider session creation
      const sessionRes = await fetch(`${providerHostedBaseUrl.replace(/\/$/, '')}/sessions`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${providerApiKey}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          reference_id: `drv_kyc_${driverId.replace(/-/g, '').slice(0, 20)}`,
          driver_id: driverId,
          flow: 'aadhaar_digilocker',
        }),
      });
      const sessionJson = await sessionRes.json().catch(() => null);
      if (!sessionRes.ok || !sessionJson?.session_id || !sessionJson?.hosted_url) {
        const errMsg = sessionJson?.error || `KYC provider session failed (HTTP ${sessionRes.status}).`;
        return jsonResponse({ error: errMsg, kycCapability }, 502);
      }

      const { data: updated } = await adminClient
        .from('driver_kyc_verifications')
        .upsert(
          {
            driver_id: driverId,
            provider: providerName,
            kyc_reference_id: String(sessionJson.session_id),
            verification_status: 'pending',
            consent_accepted: true,
            consent_at: existing?.consent_at || nowIso,
            failure_reason: null,
            updated_at: nowIso,
          },
          { onConflict: 'driver_id' },
        )
        .select('*')
        .single();

      await appendFinancialAudit(adminClient, {
        eventCategory: 'kyc',
        entityType: 'driver_kyc_verifications',
        entityId: updated?.id || null,
        actorId: auth.profile.id,
        actorRole: auth.profile.role,
        summary: `Started hosted Aadhaar KYC session ${sessionJson.session_id}.`,
      });

      return jsonResponse({
        kycCapability,
        kycVerification: updated,
        hostedKycUrl: String(sessionJson.hosted_url),
      });
    }

    if (action === 'sync_kyc') {
      const { data: existing } = await adminClient
        .from('driver_kyc_verifications')
        .select('*')
        .eq('driver_id', driverId)
        .maybeSingle();
      if (!existing?.kyc_reference_id) {
        return jsonResponse({ error: 'No external KYC verification session started yet.', kycCapability }, 404);
      }
      if (!providerConfigured) {
        return jsonResponse({ error: kycCapability.reason, kycCapability, kycVerification: existing }, 503);
      }

      const statusRes = await fetch(
        `${providerHostedBaseUrl.replace(/\/$/, '')}/sessions/${encodeURIComponent(existing.kyc_reference_id)}`,
        {
          method: 'GET',
          headers: { Authorization: `Bearer ${providerApiKey}`, Accept: 'application/json' },
        },
      );
      const statusJson = await statusRes.json().catch(() => null);
      if (!statusRes.ok || !statusJson?.status) {
        return jsonResponse({ error: `KYC status check failed (HTTP ${statusRes.status}).` }, 502);
      }

      const rawState = String(statusJson.status).toLowerCase();
      const normalized = rawState === 'verified' || rawState === 'completed'
        ? 'verified'
        : rawState === 'failed' || rawState === 'rejected'
          ? 'failed'
          : 'pending';

      const { data: synced } = await adminClient
        .from('driver_kyc_verifications')
        .update({
          verification_status: normalized,
          failure_reason: normalized === 'failed' ? String(statusJson.reason || 'Verification declined by provider.') : null,
          verified_at: normalized === 'verified' ? new Date().toISOString() : null,
          updated_at: new Date().toISOString(),
        })
        .eq('id', existing.id)
        .select('*')
        .single();

      return jsonResponse({ kycCapability, kycVerification: synced });
    }

    return jsonResponse({ error: `Unsupported action "${action}".` }, 400);
  } catch (err) {
    return jsonResponse(
      { error: err instanceof Error ? err.message : 'Identity verification error.' },
      500,
    );
  }
});
