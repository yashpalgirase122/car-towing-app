// ============================================================================
// Edge Function: onboard-driver-linked-account (TEST MODE ONLY)
// Handles Driver bank beneficiary onboarding & Razorpay Route v2 Linked
// Account registration/status sync without exposing sensitive secrets.
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import {
  appendFinancialAudit,
  CORS_HEADERS,
  getRazorpayTestEnv,
  getServiceSupabaseClient,
  isRouteEnvEnabled,
  jsonResponse,
  requireAuthenticatedProfile,
} from '../_shared/supabase-edge.ts';

function cleanIfsc(raw: unknown): string {
  return String(raw || '').trim().toUpperCase();
}

function isValidIfsc(ifsc: string): boolean {
  return /^[A-Z]{4}0[A-Z0-9]{6}$/.test(ifsc);
}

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
    const action = String(body?.action || 'status').trim();

    let driverId = String(body?.driverId || '').trim();
    if (auth.profile.role === 'driver') {
      const { data: drvRow } = await adminClient
        .from('drivers')
        .select('id, user_id, verification_status')
        .eq('user_id', auth.profile.id)
        .maybeSingle();
      if (!drvRow) {
        return jsonResponse({ error: 'Driver profile not found.' }, 404);
      }
      driverId = drvRow.id;
    } else if (!driverId && action !== 'list_all') {
      return jsonResponse({ error: 'driverId is required for Admin actions.' }, 400);
    }

    const rzpCheck = getRazorpayTestEnv(false);
    const routeEnabledEnv = isRouteEnvEnabled();
    const { data: settings } = await adminClient
      .from('platform_settings')
      .select('razorpay_enabled, razorpay_route_enabled')
      .eq('id', true)
      .maybeSingle();

    const routeCapability = {
      razorpayTestConfigured: rzpCheck.configured,
      routeEnabledInSettings: Boolean(settings?.razorpay_route_enabled),
      routeEnabledInEnv: routeEnabledEnv,
      routeEligible: Boolean(rzpCheck.configured && settings?.razorpay_route_enabled && routeEnabledEnv),
      reason: !rzpCheck.configured
        ? rzpCheck.reason
        : !routeEnabledEnv
          ? 'RAZORPAY_ROUTE_ENABLED is not enabled in Supabase Edge Function secrets.'
          : !settings?.razorpay_route_enabled
            ? 'Razorpay Route split transfers are currently disabled in Admin Platform Settings.'
            : null,
    };

    if (action === 'status') {
      const { data: account } = await adminClient
        .from('driver_payout_accounts')
        .select('*')
        .eq('driver_id', driverId)
        .maybeSingle();
      return jsonResponse({ routeCapability, payoutAccount: account || null });
    }

    const { data: targetDriver } = await adminClient
      .from('drivers')
      .select('id, user_id, verification_status, city')
      .eq('id', driverId)
      .maybeSingle();

    if (!targetDriver) {
      return jsonResponse({ error: 'Target driver record not found.' }, 404);
    }
    if (targetDriver.verification_status !== 'approved') {
      return jsonResponse(
        { error: 'Driver account must be verified and approved before payout onboarding.', routeCapability },
        403,
      );
    }

    if (action === 'sync') {
      const { data: existing } = await adminClient
        .from('driver_payout_accounts')
        .select('*')
        .eq('driver_id', driverId)
        .maybeSingle();
      if (!existing?.razorpay_linked_account_id) {
        return jsonResponse({ error: 'No Razorpay Linked Account ID is registered for this driver yet.', routeCapability }, 404);
      }
      if (!routeCapability.routeEligible) {
        return jsonResponse({ error: routeCapability.reason || 'Razorpay Route is not activated.', routeCapability, payoutAccount: existing }, 503);
      }

      const authHeader = `Basic ${btoa(`${rzpCheck.keyId}:${rzpCheck.keySecret}`)}`;
      const accRes = await fetch(
        `https://api.razorpay.com/v2/accounts/${encodeURIComponent(existing.razorpay_linked_account_id)}`,
        { method: 'GET', headers: { Authorization: authHeader, Accept: 'application/json' } },
      );
      const accJson = await accRes.json().catch(() => null);
      if (!accRes.ok || !accJson?.id) {
        const reason = accJson?.error?.description || `Razorpay Linked Account lookup failed (HTTP ${accRes.status}).`;
        await adminClient
          .from('driver_payout_accounts')
          .update({ last_sync_error: reason, updated_at: new Date().toISOString() })
          .eq('id', existing.id);
        return jsonResponse({ error: reason, routeCapability }, 502);
      }

      const nextKyc = String(accJson.status || existing.kyc_status).toLowerCase();
      const activated = nextKyc === 'activated';
      const bankStatus = activated
        ? 'verified'
        : nextKyc === 'suspended'
          ? 'failed'
          : 'pending';
      const { data: updatedAcc } = await adminClient
        .from('driver_payout_accounts')
        .update({
          kyc_status: ['created', 'under_review', 'activated', 'needs_clarification', 'suspended'].includes(nextKyc)
            ? nextKyc
            : existing.kyc_status,
          bank_verification_status: bankStatus,
          payouts_enabled: activated,
          last_sync_error: null,
          updated_at: new Date().toISOString(),
        })
        .eq('id', existing.id)
        .select('*')
        .single();

      await appendFinancialAudit(adminClient, {
        eventCategory: 'linked_account',
        entityType: 'driver_payout_accounts',
        entityId: existing.id,
        actorId: auth.profile.id,
        actorRole: auth.profile.role,
        summary: `Synced Linked Account ${existing.razorpay_linked_account_id} => ${updatedAcc?.kyc_status}`,
      });

      return jsonResponse({ routeCapability, payoutAccount: updatedAcc });
    }

    if (action === 'onboard_upi') {
      const upiId = String(body?.upiId || '').trim().toLowerCase();
      if (!/^[a-zA-Z0-9._-]{2,256}@[a-zA-Z]{2,64}$/.test(upiId)) {
        return jsonResponse({ error: 'Enter a valid UPI ID (e.g. driver@okicici).' }, 400);
      }
      const upiSupportedInWorkflow =
        (Deno.env.get('RAZORPAYX_VPA_PAYOUT_ENABLED') || '').trim().toLowerCase() === 'true';

      const { data: existing } = await adminClient
        .from('driver_payout_accounts')
        .select('*')
        .eq('driver_id', driverId)
        .maybeSingle();

      const nextUpiStatus = upiSupportedInWorkflow && rzpCheck.configured
        ? 'pending'
        : 'unsupported';
      const message = upiSupportedInWorkflow
        ? 'UPI ID recorded; VPA validation pending provider confirmation.'
        : 'UPI ID saved for reference, but automated Razorpay Route payouts currently support verified Bank Accounts only.';

      if (existing) {
        const { data: updated, error: upErr } = await adminClient
          .from('driver_payout_accounts')
          .update({
            upi_id: upiId,
            upi_verification_status: nextUpiStatus,
            upi_supported_for_route: upiSupportedInWorkflow,
            updated_at: new Date().toISOString(),
          })
          .eq('id', existing.id)
          .select('*')
          .single();
        if (upErr) {
          return jsonResponse({ error: upErr.message }, 500);
        }
        await appendFinancialAudit(adminClient, {
          eventCategory: 'upi_verification',
          entityType: 'driver_payout_accounts',
          entityId: existing.id,
          actorId: auth.profile.id,
          actorRole: auth.profile.role,
          summary: `UPI update (${nextUpiStatus}); routeSupported=${upiSupportedInWorkflow}`,
        });
        return jsonResponse({
          routeCapability,
          payoutAccount: updated,
          upiSupportedForRoute: upiSupportedInWorkflow,
          message,
        });
      }

      const { data: inserted, error: insErr } = await adminClient
        .from('driver_payout_accounts')
        .insert({
          driver_id: driverId,
          account_holder_name: auth.profile.full_name || 'Driver Partner',
          bank_account_last4: '0000',
          ifsc_code: 'PENDINGIFSC',
          beneficiary_email: auth.profile.email || 'driver@cartowing.local',
          beneficiary_phone: auth.profile.phone || '0000000000',
          bank_verification_status: 'not_submitted',
          upi_id: upiId,
          upi_verification_status: nextUpiStatus,
          upi_supported_for_route: upiSupportedInWorkflow,
          preferred_payout_method: 'bank_account',
        })
        .select('*')
        .single();
      if (insErr) {
        return jsonResponse({ error: insErr.message }, 500);
      }
      return jsonResponse({
        routeCapability,
        payoutAccount: inserted,
        upiSupportedForRoute: upiSupportedInWorkflow,
        message,
      });
    }

    if (action === 'set_preferred_method') {
      const preferredMethod = String(body?.preferredMethod || '').trim();
      if (!['bank_account', 'upi'].includes(preferredMethod)) {
        return jsonResponse({ error: 'Preferred payout method must be bank_account or upi.' }, 400);
      }
      const { data: existing } = await adminClient
        .from('driver_payout_accounts')
        .select('*')
        .eq('driver_id', driverId)
        .maybeSingle();
      if (!existing) {
        return jsonResponse({ error: 'Add and verify a payout account first.' }, 404);
      }
      if (preferredMethod === 'upi') {
        if (!existing.upi_supported_for_route) {
          return jsonResponse(
            { error: 'UPI payouts are not supported by the active Razorpay Route settlement workflow. Select Bank Account instead.' },
            400,
          );
        }
        if (existing.upi_verification_status !== 'verified') {
          return jsonResponse({ error: 'Only a verified UPI ID can be selected as your payout destination.' }, 400);
        }
      } else if (existing.bank_account_last4 === '0000') {
        return jsonResponse({ error: 'Please submit your bank account details first.' }, 400);
      }

      const { data: updated, error: upErr } = await adminClient
        .from('driver_payout_accounts')
        .update({
          preferred_payout_method: preferredMethod,
          updated_at: new Date().toISOString(),
        })
        .eq('id', existing.id)
        .select('*')
        .single();
      if (upErr) return jsonResponse({ error: upErr.message }, 500);
      return jsonResponse({ routeCapability, payoutAccount: updated });
    }

    if (action === 'onboard' || action === 'onboard_bank') {
      const accountHolderName = String(body?.accountHolderName || '').trim();
      const bankName = String(body?.bankName || '').trim();
      const rawAccountNumber = String(body?.accountNumber || '').replace(/\s+/g, '');
      const confirmAccountNumber = String(body?.confirmAccountNumber || rawAccountNumber).replace(/\s+/g, '');
      const ifscCode = cleanIfsc(body?.ifscCode);
      const beneficiaryEmail = String(body?.email || auth.profile.email || '').trim();
      const beneficiaryPhone = String(body?.phone || auth.profile.phone || '').trim();
      const consentAccepted = Boolean(body?.consentAccepted);

      if (accountHolderName.length < 3) {
        return jsonResponse({ error: 'Beneficiary full legal name is required.' }, 400);
      }
      if (!/^\d{9,18}$/.test(rawAccountNumber)) {
        return jsonResponse({ error: 'Enter a valid 9 to 18 digit bank account number.' }, 400);
      }
      if (rawAccountNumber !== confirmAccountNumber) {
        return jsonResponse({ error: 'Bank account number and confirmation do not match.' }, 400);
      }
      if (!isValidIfsc(ifscCode)) {
        return jsonResponse({ error: 'Enter a valid 11-character IFSC code (e.g. HDFC0001234).' }, 400);
      }
      if (!beneficiaryEmail.includes('@') || beneficiaryPhone.length < 8) {
        return jsonResponse({ error: 'Valid beneficiary email and phone are required.' }, 400);
      }
      if (!consentAccepted) {
        return jsonResponse({ error: 'Explicit payout and KYC consent is required before submitting.' }, 400);
      }

      const last4 = rawAccountNumber.slice(-4);
      const { data: upserted, error: upsErr } = await adminClient
        .from('driver_payout_accounts')
        .upsert(
          {
            driver_id: driverId,
            account_holder_name: accountHolderName,
            bank_name: bankName || null,
            bank_account_last4: last4,
            ifsc_code: ifscCode,
            beneficiary_email: beneficiaryEmail,
            beneficiary_phone: beneficiaryPhone,
            business_type: 'individual',
            payout_consent_accepted: true,
            payout_consent_at: new Date().toISOString(),
            kyc_status: 'not_submitted',
            bank_verification_status: 'pending',
            preferred_payout_method: 'bank_account',
            payouts_enabled: false,
            updated_at: new Date().toISOString(),
          },
          { onConflict: 'driver_id' },
        )
        .select('*')
        .single();

      if (upsErr || !upserted) {
        return jsonResponse({ error: upsErr?.message || 'Unable to save driver payout details.' }, 500);
      }

      if (!routeCapability.routeEligible) {
        await adminClient
          .from('driver_payout_accounts')
          .update({
            last_sync_error: routeCapability.reason || 'Razorpay Route requires merchant activation.',
            updated_at: new Date().toISOString(),
          })
          .eq('id', upserted.id);

        await appendFinancialAudit(adminClient, {
          eventCategory: 'linked_account',
          entityType: 'driver_payout_accounts',
          entityId: upserted.id,
          actorId: auth.profile.id,
          actorRole: auth.profile.role,
          summary: `Saved masked bank setup (****${last4}); Razorpay Route activation pending.`,
        });

        return jsonResponse({
          savedLocally: true,
          routeSubmitted: false,
          routeCapability,
          payoutAccount: {
            ...upserted,
            last_sync_error: routeCapability.reason,
          },
        });
      }

      // Official Razorpay Route v2 Linked Account creation
      const authHeader = `Basic ${btoa(`${rzpCheck.keyId}:${rzpCheck.keySecret}`)}`;
      const createAccRes = await fetch('https://api.razorpay.com/v2/accounts', {
        method: 'POST',
        headers: {
          Authorization: authHeader,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          email: beneficiaryEmail,
          phone: beneficiaryPhone,
          type: 'route',
          reference_id: `drv_${driverId.replace(/-/g, '').slice(0, 24)}`,
          legal_business_name: accountHolderName,
          business_type: 'individual',
          contact_name: accountHolderName,
          profile: {
            category: 'transportation',
            subcategory: 'cab_hailing',
            addresses: {
              registered: {
                street1: `${targetDriver.city || 'Mumbai'} Service Zone`,
                street2: 'Maharashtra',
                city: targetDriver.city || 'Mumbai',
                state: 'MH',
                postal_code: '400001',
                country: 'IN',
              },
            },
          },
        }),
      });
      const accPayload = await createAccRes.json().catch(() => null);
      if (!createAccRes.ok || !accPayload?.id) {
        const errMsg =
          accPayload?.error?.description ||
          `Razorpay Route account creation rejected (HTTP ${createAccRes.status}). Verify Route is activated on your Razorpay account.`;
        await adminClient
          .from('driver_payout_accounts')
          .update({ last_sync_error: errMsg, updated_at: new Date().toISOString() })
          .eq('id', upserted.id);
        return jsonResponse({
          savedLocally: true,
          routeSubmitted: false,
          error: errMsg,
          routeCapability,
          payoutAccount: { ...upserted, last_sync_error: errMsg },
        }, 502);
      }

      const linkedAccId = String(accPayload.id);
      // Request Route product & attach settlement bank account (accountNumber forwarded securely only to Razorpay API)
      const prodRes = await fetch(
        `https://api.razorpay.com/v2/accounts/${encodeURIComponent(linkedAccId)}/products`,
        {
          method: 'POST',
          headers: {
            Authorization: authHeader,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            product_name: 'route',
            tnc_accepted: true,
          }),
        },
      );
      const prodJson = await prodRes.json().catch(() => null);
      const productId = prodJson?.id ? String(prodJson.id) : null;

      let bankUpdateError: string | null = null;
      if (productId) {
        const cfgRes = await fetch(
          `https://api.razorpay.com/v2/accounts/${encodeURIComponent(linkedAccId)}/products/${encodeURIComponent(productId)}`,
          {
            method: 'PATCH',
            headers: {
              Authorization: authHeader,
              'Content-Type': 'application/json',
            },
            body: JSON.stringify({
              settlements: {
                account_number: rawAccountNumber,
                ifsc_code: ifscCode,
                beneficiary_name: accountHolderName,
              },
              tnc_accepted: true,
            }),
          },
        );
        if (!cfgRes.ok) {
          const cfgErr = await cfgRes.json().catch(() => null);
          bankUpdateError = cfgErr?.error?.description || `Bank settlement configuration returned HTTP ${cfgRes.status}.`;
        }
      }

      const rawStatus = String(accPayload.status || 'created').toLowerCase();
      const kycStatus = ['created', 'under_review', 'activated', 'needs_clarification', 'suspended'].includes(rawStatus)
        ? rawStatus
        : 'created';

      const { data: finalizedAcc } = await adminClient
        .from('driver_payout_accounts')
        .update({
          razorpay_linked_account_id: linkedAccId,
          razorpay_product_id: productId,
          kyc_status: kycStatus,
          bank_verification_status:
            kycStatus === 'activated' && !bankUpdateError
              ? 'verified'
              : bankUpdateError
                ? 'failed'
                : 'pending',
          payouts_enabled: kycStatus === 'activated' && !bankUpdateError,
          last_sync_error: bankUpdateError,
          updated_at: new Date().toISOString(),
        })
        .eq('id', upserted.id)
        .select('*')
        .single();

      await appendFinancialAudit(adminClient, {
        eventCategory: 'linked_account',
        entityType: 'driver_payout_accounts',
        entityId: upserted.id,
        actorId: auth.profile.id,
        actorRole: auth.profile.role,
        summary: `Onboarded Razorpay Route account ${linkedAccId} (${kycStatus})`,
        metadata: { linkedAccId, productId, kycStatus },
      });

      return jsonResponse({
        savedLocally: true,
        routeSubmitted: true,
        routeCapability,
        payoutAccount: finalizedAcc,
      });
    }

    return jsonResponse({ error: `Unsupported action "${action}".` }, 400);
  } catch (err) {
    return jsonResponse(
      { error: err instanceof Error ? err.message : 'Driver payout onboarding failed.' },
      500,
    );
  }
});
