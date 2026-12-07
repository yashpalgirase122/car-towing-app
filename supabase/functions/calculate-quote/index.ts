// ============================================================================
// Edge Function: calculate-quote
// Validates Mumbai/Navi Mumbai pickup polygon, fetches trusted OSRM route
// distance, verifies active service_pricing for vehicle_category, and saves an
// immutable expiring quote snapshot (never trusts client distances or prices).
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import {
  calculateQuoteBreakdown,
  getServiceAreaMatch,
  normalizeCoords,
  normalizeVehicleCategory,
  SERVICE_AREA_ERROR,
} from '../_shared/pricing-core.ts';
import {
  CORS_HEADERS,
  fetchTrustedOsrmRoute,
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
    const auth = await requireAuthenticatedProfile(req, adminClient, ['customer', 'admin']);
    if ('error' in auth) return auth.error;

    const body = await req.json().catch(() => ({}));
    const { data: settings } = await adminClient
      .from('platform_settings')
      .select('commission_percent, cash_enabled, razorpay_enabled, razorpay_route_enabled, currency, quote_ttl_minutes')
      .eq('id', true)
      .maybeSingle();

    const rzpCheck = getRazorpayTestEnv(false);
    const routeEnabledEnv = String(Deno.env.get('RAZORPAY_ROUTE_ENABLED') || '').trim().toLowerCase() === 'true';
    const capabilities = {
      cashAvailable: Boolean(settings?.cash_enabled ?? true),
      onlineAvailable: Boolean(settings?.razorpay_enabled && rzpCheck.configured),
      routeAvailable: Boolean(settings?.razorpay_enabled && settings?.razorpay_route_enabled && rzpCheck.configured && routeEnabledEnv),
      testModeOnly: true,
      supportedOnlineMethods: ['UPI', 'Cards', 'Net Banking', 'Wallets'],
      onlineUnavailableReason: !settings?.razorpay_enabled
        ? 'Online payment is currently disabled by administrator.'
        : !rzpCheck.configured
          ? 'Online payment is temporarily unavailable. Cash payment is available.'
          : null,
    };

    if (body?.action === 'capabilities') {
      return jsonResponse({ capabilities, settings: { commissionPercent: settings?.commission_percent ?? 25, quoteTtlMinutes: settings?.quote_ttl_minutes ?? 15, currency: 'INR' } });
    }

    const serviceId = String(body?.serviceId || '').trim();
    const serviceName = String(body?.serviceName || '').trim();
    const vehicleCategory = normalizeVehicleCategory(body?.vehicleCategory);
    const vehicleTypeLabel = String(body?.vehicleTypeLabel || body?.vehicleCategory || '').trim();
    const carModel = String(body?.carModel || '').trim();
    const pickupAddress = String(body?.pickupAddress || '').trim();
    const dropAddress = String(body?.dropAddress || '').trim();
    const paymentMethod = body?.paymentMethod === 'razorpay' ? 'razorpay' : 'cash';

    const pickupCoords = normalizeCoords(body?.pickupCoords);
    const dropCoords = normalizeCoords(body?.dropCoords);

    if (!pickupCoords || !dropCoords) {
      return jsonResponse({ error: 'Both pickup and drop coordinates are required to calculate a quote.', capabilities }, 400);
    }

    const pickupArea = getServiceAreaMatch(pickupCoords);
    if (!pickupArea.allowed) {
      return jsonResponse({ error: SERVICE_AREA_ERROR, capabilities }, 400);
    }

    if (!vehicleCategory) {
      return jsonResponse({ error: 'Please select a valid vehicle category (Car, SUV, or Commercial vehicle).', capabilities }, 400);
    }
    if (carModel.length < 2 || pickupAddress.length < 3 || dropAddress.length < 3) {
      return jsonResponse({ error: 'Complete pickup, drop, and vehicle model details before requesting a quote.', capabilities }, 400);
    }

    if (paymentMethod === 'cash' && !capabilities.cashAvailable) {
      return jsonResponse({ error: 'Cash payment is currently unavailable.', capabilities }, 400);
    }
    if (paymentMethod === 'razorpay' && !capabilities.onlineAvailable) {
      return jsonResponse({ error: capabilities.onlineUnavailableReason || 'Online payment is temporarily unavailable.', capabilities }, 400);
    }

    const serviceQuery = serviceId
      ? adminClient.from('services').select('id, service_name, is_active').eq('id', serviceId).maybeSingle()
      : adminClient.from('services').select('id, service_name, is_active').eq('service_name', serviceName).maybeSingle();
    const { data: svcRow, error: svcErr } = await serviceQuery;
    if (svcErr || !svcRow || !svcRow.is_active) {
      return jsonResponse({ error: 'Selected towing service is unavailable.', capabilities }, 400);
    }

    const nowIso = new Date().toISOString();
    const { data: pricingRow, error: pricingErr } = await adminClient
      .from('service_pricing')
      .select('id, base_fare_paise, included_distance_km, extra_per_km_paise, minimum_fare_paise, waiting_free_minutes, waiting_charge_per_min_paise, permitted_additional_charges, effective_until')
      .eq('service_id', svcRow.id)
      .eq('vehicle_category', vehicleCategory)
      .eq('is_active', true)
      .lte('effective_from', nowIso)
      .order('effective_from', { ascending: false })
      .limit(1)
      .maybeSingle();

    if (pricingErr || !pricingRow || (pricingRow.effective_until && pricingRow.effective_until <= nowIso)) {
      const catName = vehicleCategory === 'suv' ? 'SUV' : vehicleCategory === 'commercial' ? 'Commercial vehicle' : 'Car';
      return jsonResponse(
        {
          error: `Pricing has not been configured yet for ${svcRow.service_name} (${catName}). Please choose another option or contact support.`,
          code: 'PRICING_NOT_CONFIGURED',
          capabilities,
        },
        422,
      );
    }

    // Server-side OSRM route verification (never trusts browser-submitted distances)
    const route = await fetchTrustedOsrmRoute(pickupCoords, dropCoords);

    // Optional approved additional charges selected by ID/label from pricingRow.permitted_additional_charges
    const requestedAddonCodes = Array.isArray(body?.selectedAddonCodes)
      ? body.selectedAddonCodes.map((c: unknown) => String(c))
      : [];
    const permittedList = Array.isArray(pricingRow.permitted_additional_charges)
      ? pricingRow.permitted_additional_charges
      : [];
    const selectedAddons = permittedList.filter((item: Record<string, unknown>) =>
      item && typeof item.code === 'string' && requestedAddonCodes.includes(item.code) && Number(item.amount_paise) >= 0,
    );
    const approvedAdditionalChargesPaise = selectedAddons.reduce(
      (sum: number, item: Record<string, unknown>) => sum + Math.round(Number(item.amount_paise || 0)),
      0,
    );

    const commissionPercent = Number(settings?.commission_percent ?? 25);
    const ttlMinutes = Number(settings?.quote_ttl_minutes ?? 15);
    const calc = calculateQuoteBreakdown({
      routeDistanceMeters: route.distanceMeters,
      baseFarePaise: pricingRow.base_fare_paise,
      includedDistanceKm: pricingRow.included_distance_km,
      extraPerKmPaise: pricingRow.extra_per_km_paise,
      minimumFarePaise: pricingRow.minimum_fare_paise,
      approvedAdditionalChargesPaise,
      commissionPercent,
    });

    const formattedPickup = `${pickupAddress.replace(/\s*\([^)]*\)\s*$/, '').trim()} (${pickupCoords.lat.toFixed(5)}, ${pickupCoords.lng.toFixed(5)})`;
    const formattedDrop = `${dropAddress.replace(/\s*\([^)]*\)\s*$/, '').trim()} (${dropCoords.lat.toFixed(5)}, ${dropCoords.lng.toFixed(5)})`;
    const expiresAt = new Date(Date.now() + ttlMinutes * 60 * 1000).toISOString();

    const { data: savedQuote, error: qErr } = await adminClient
      .from('booking_price_quotes')
      .insert({
        customer_id: auth.profile.id,
        service_id: svcRow.id,
        service_pricing_id: pricingRow.id,
        service_name_snapshot: svcRow.service_name,
        vehicle_category: vehicleCategory,
        vehicle_type_label: vehicleTypeLabel || (vehicleCategory === 'suv' ? 'SUV' : vehicleCategory === 'commercial' ? 'Commercial vehicle' : 'Car'),
        car_model: carModel,
        pickup_location: formattedPickup,
        drop_location: formattedDrop,
        pickup_lat: pickupCoords.lat,
        pickup_lng: pickupCoords.lng,
        drop_lat: dropCoords.lat,
        drop_lng: dropCoords.lng,
        route_distance_meters: calc.routeDistanceMeters,
        route_duration_seconds: route.durationSeconds,
        base_fare_paise: calc.baseFarePaise,
        included_distance_km: calc.includedDistanceKm,
        extra_per_km_paise: calc.extraPerKmPaise,
        minimum_fare_paise: calc.minimumFarePaise,
        extra_distance_meters: calc.extraDistanceMeters,
        extra_distance_charge_paise: calc.extraDistanceChargePaise,
        approved_additional_charges_paise: calc.approvedAdditionalChargesPaise,
        additional_charges_detail: selectedAddons,
        total_amount_paise: calc.totalAmountPaise,
        commission_percent_snapshot: calc.commissionPercentSnapshot,
        platform_commission_paise: calc.platformCommissionPaise,
        driver_share_paise: calc.driverSharePaise,
        currency: 'INR',
        payment_method: paymentMethod,
        quote_status: 'pending_acceptance',
        expires_at: expiresAt,
      })
      .select('*')
      .single();

    if (qErr || !savedQuote) {
      return jsonResponse({ error: qErr?.message || 'Unable to generate fare quote.', capabilities }, 500);
    }

    return jsonResponse({
      capabilities,
      quote: savedQuote,
      routeSummary: {
        distanceMeters: route.distanceMeters,
        durationSeconds: route.durationSeconds,
        combinedText: route.combinedText,
        pickupZone: pickupArea.zoneLabel,
      },
    });
  } catch (err) {
    return jsonResponse(
      { error: err instanceof Error ? err.message : 'Unable to calculate quote. Please retry.' },
      500,
    );
  }
});
