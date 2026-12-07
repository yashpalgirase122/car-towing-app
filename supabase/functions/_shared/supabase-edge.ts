// ============================================================================
// CAR TOWING APP - Shared Supabase Edge Function Helpers
// Handles CORS, JWT user lookup, OSRM trusted routing, and booking creation.
// ============================================================================

import { createClient, SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { dispatchNewBookingPush } from './fcm-v1.ts';
import { validateRazorpayTestCredentials } from './pricing-core.ts';

export const CORS_HEADERS: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

export function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      'Content-Type': 'application/json; charset=utf-8',
    },
  });
}

export function getServiceSupabaseClient(): SupabaseClient {
  const url = Deno.env.get('SUPABASE_URL') || '';
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
  if (!url || !serviceRoleKey) {
    throw new Error('Backend service configuration is missing.');
  }
  return createClient(url, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

export function getUserSupabaseClient(req: Request): SupabaseClient {
  const url = Deno.env.get('SUPABASE_URL') || '';
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') || '';
  const authHeader = req.headers.get('Authorization') || '';
  if (!url || !anonKey) {
    throw new Error('Supabase anon configuration is missing.');
  }
  return createClient(url, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

export async function requireAuthenticatedProfile(
  req: Request,
  adminClient: SupabaseClient,
  allowedRoles: Array<'customer' | 'driver' | 'admin'>,
) {
  const authHeader = req.headers.get('Authorization') || '';
  const token = authHeader.replace(/^Bearer\s+/i, '').trim();
  if (!token) {
    return { error: jsonResponse({ error: 'Authentication required.' }, 401) };
  }

  const { data: userData, error: userErr } = await adminClient.auth.getUser(token);
  if (userErr || !userData?.user) {
    return { error: jsonResponse({ error: 'Invalid or expired session.' }, 401) };
  }

  const { data: profile, error: profErr } = await adminClient
    .from('profiles')
    .select('id, full_name, phone, email, role, account_status')
    .eq('id', userData.user.id)
    .maybeSingle();

  if (profErr || !profile) {
    return { error: jsonResponse({ error: 'Account profile not found.' }, 403) };
  }
  if (profile.account_status !== 'active') {
    return { error: jsonResponse({ error: 'This account is suspended.' }, 403) };
  }
  if (!allowedRoles.includes(profile.role)) {
    return { error: jsonResponse({ error: 'You do not have permission to perform this action.' }, 403) };
  }

  return { user: userData.user, profile };
}

export function getRazorpayTestEnv(requireWebhook = false) {
  return validateRazorpayTestCredentials({
    keyId: Deno.env.get('RAZORPAY_KEY_ID'),
    keySecret: Deno.env.get('RAZORPAY_KEY_SECRET'),
    webhookSecret: Deno.env.get('RAZORPAY_WEBHOOK_SECRET'),
    requireWebhook,
  });
}

export function isRouteEnvEnabled(): boolean {
  return String(Deno.env.get('RAZORPAY_ROUTE_ENABLED') || '').trim().toLowerCase() === 'true';
}

export async function appendFinancialAudit(
  adminClient: SupabaseClient,
  entry: {
    eventCategory: 'pricing' | 'payment' | 'commission' | 'linked_account' | 'transfer' | 'refund' | 'reversal' | 'settlement';
    entityType: string;
    entityId?: string | null;
    actorId?: string | null;
    actorRole?: string | null;
    summary: string;
    metadata?: Record<string, unknown>;
  },
) {
  try {
    await adminClient.from('financial_audit_log').insert({
      event_category: entry.eventCategory,
      entity_type: entry.entityType,
      entity_id: entry.entityId || null,
      actor_id: entry.actorId || null,
      actor_role: entry.actorRole || null,
      summary: entry.summary,
      metadata: entry.metadata || {},
    });
  } catch {
    // Audit logging is best-effort for backward schema compatibility
  }
}

export async function fetchTrustedOsrmRoute(
  pickup: { lat: number; lng: number },
  drop: { lat: number; lng: number },
) {
  const url = `https://router.project-osrm.org/route/v1/driving/${pickup.lng},${pickup.lat};${drop.lng},${drop.lat}?overview=false`;
  const res = await fetch(url, { headers: { Accept: 'application/json' } });
  if (!res.ok) {
    throw new Error('Unable to calculate driving route right now. Please try again.');
  }
  const data = await res.json();
  const route = Array.isArray(data?.routes) ? data.routes[0] : null;
  const distMeters = Math.round(Number(route?.distance));
  const durSecs = Math.round(Number(route?.duration));
  if (!route || data?.code !== 'Ok' || !Number.isFinite(distMeters) || distMeters <= 0 || !Number.isFinite(durSecs) || durSecs < 0) {
    throw new Error('No drivable road route was returned between these two locations.');
  }
  const kmText = (distMeters / 1000).toFixed(1);
  const mins = Math.max(1, Math.round(durSecs / 60));
  return {
    distanceMeters: distMeters,
    durationSeconds: durSecs,
    combinedText: `${kmText} km (~${mins} min)`,
  };
}

/**
 * Idempotently creates the dispatchable Pending booking from an accepted/captured quote
 * so webhook and browser verification never duplicate a booking row.
 */
export async function finalizeBookingFromQuote(
  adminClient: SupabaseClient,
  quote: Record<string, unknown>,
  paymentId: string | null = null,
) {
  if (quote.booking_id) {
    const { data: existingBooking } = await adminClient
      .from('bookings')
      .select('id, booking_code, customer_id, driver_id, service_id, service, pickup_location, drop_location, vehicle_type, car_model, estimated_distance, status, created_at, updated_at')
      .eq('id', quote.booking_id)
      .maybeSingle();

    if (existingBooking) {
      if (paymentId) {
        await adminClient
          .from('payments')
          .update({ booking_id: existingBooking.id, updated_at: new Date().toISOString() })
          .eq('id', paymentId)
          .is('booking_id', null);
      }
      return existingBooking;
    }
  }

  const distKm = (Number(quote.route_distance_meters) / 1000).toFixed(1);
  const mins = Math.max(1, Math.round(Number(quote.route_duration_seconds || 0) / 60));

  const { data: insertedBooking, error: insErr } = await adminClient
    .from('bookings')
    .insert({
      customer_id: quote.customer_id,
      service_id: quote.service_id,
      service: quote.service_name_snapshot,
      pickup_location: quote.pickup_location,
      drop_location: quote.drop_location,
      vehicle_type: quote.vehicle_type_label,
      car_model: quote.car_model,
      estimated_distance: `${distKm} km (~${mins} min)`,
      status: 'Pending',
    })
    .select('id, booking_code, customer_id, driver_id, service_id, service, pickup_location, drop_location, vehicle_type, car_model, estimated_distance, status, created_at, updated_at')
    .single();

  if (insErr || !insertedBooking) {
    throw new Error(insErr?.message || 'Unable to create booking record.');
  }

  await adminClient
    .from('booking_price_quotes')
    .update({
      booking_id: insertedBooking.id,
      quote_status: 'consumed',
      accepted_at: quote.accepted_at || new Date().toISOString(),
    })
    .eq('id', quote.id);

  if (paymentId) {
    await adminClient
      .from('payments')
      .update({
        booking_id: insertedBooking.id,
        updated_at: new Date().toISOString(),
      })
      .eq('id', paymentId);
  }

  try {
    await dispatchNewBookingPush(adminClient, String(insertedBooking.id));
  } catch {
    // Push notification errors must never abort confirmed booking creation
  }

  return insertedBooking;
}
