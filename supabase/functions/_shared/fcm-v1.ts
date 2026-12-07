// ============================================================================
// CAR TOWING APP - Firebase Cloud Messaging (FCM HTTP v1) Push Dispatcher
// Uses FIREBASE_SERVICE_ACCOUNT_JSON strictly from Supabase Edge Function
// secrets (NEVER exposed to Flutter or Web frontends).
// Handles eligible nearby driver filtering (Haversine radius <= 35 km),
// duplicate-prevention via booking_notifications_log unique constraints,
// customer assignment notifications, and competing-driver invalidation pushes.
// ============================================================================

import { SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';

interface ServiceAccountJson {
  project_id: string;
  private_key: string;
  client_email: string;
  token_uri?: string;
}

const DEFAULT_DISPATCH_RADIUS_KM = 35;

let cachedAccessToken: string | null = null;
let cachedTokenExpiryMs = 0;

function base64UrlEncode(input: Uint8Array | string): string {
  const bytes = typeof input === 'string' ? new TextEncoder().encode(input) : input;
  let binary = '';
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const clean = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s+/g, '');
  const binary = atob(clean);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes.buffer;
}

export function haversineKm(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const R = 6371;
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

export function formatInrFromPaise(paise: number): string {
  const rupees = Math.round(Number(paise || 0)) / 100;
  return Number.isInteger(rupees) ? `₹${rupees.toFixed(0)}` : `₹${rupees.toFixed(2)}`;
}

export function getFcmServiceAccount(): ServiceAccountJson | null {
  const raw = (
    Deno.env.get('FIREBASE_SERVICE_ACCOUNT_JSON') ||
    Deno.env.get('FCM_SERVICE_ACCOUNT_JSON') ||
    ''
  ).trim();
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw) as ServiceAccountJson;
    if (!parsed?.project_id || !parsed?.private_key || !parsed?.client_email) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

async function getGoogleOAuthAccessToken(sa: ServiceAccountJson): Promise<string> {
  if (cachedAccessToken && Date.now() < cachedTokenExpiryMs - 60_000) {
    return cachedAccessToken;
  }
  const nowSec = Math.floor(Date.now() / 1000);
  const header = base64UrlEncode(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = base64UrlEncode(
    JSON.stringify({
      iss: sa.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: sa.token_uri || 'https://oauth2.googleapis.com/token',
      iat: nowSec,
      exp: nowSec + 3600,
    }),
  );
  const signingInput = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToArrayBuffer(sa.private_key),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sigBuf = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    key,
    new TextEncoder().encode(signingInput),
  );
  const assertion = `${signingInput}.${base64UrlEncode(new Uint8Array(sigBuf))}`;

  const tokenRes = await fetch(sa.token_uri || 'https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  const tokenJson = await tokenRes.json().catch(() => null);
  if (!tokenRes.ok || !tokenJson?.access_token) {
    throw new Error(
      tokenJson?.error_description || tokenJson?.error || `OAuth2 token request failed (${tokenRes.status}).`,
    );
  }
  cachedAccessToken = String(tokenJson.access_token);
  cachedTokenExpiryMs = Date.now() + Number(tokenJson.expires_in || 3600) * 1000;
  return cachedAccessToken;
}

async function sendSingleFcmMessage(params: {
  sa: ServiceAccountJson;
  accessToken: string;
  fcmToken: string;
  title: string;
  body: string;
  data: Record<string, string>;
}): Promise<{ ok: true; messageId: string } | { ok: false; unregistered: boolean; error: string }> {
  const endpoint = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(params.sa.project_id)}/messages:send`;
  const res = await fetch(endpoint, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${params.accessToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      message: {
        token: params.fcmToken,
        notification: {
          title: params.title,
          body: params.body,
        },
        data: params.data,
        android: {
          priority: 'HIGH',
          notification: {
            channel_id: 'car_towing_bookings',
            sound: 'default',
            click_action: 'FLUTTER_NOTIFICATION_CLICK',
          },
        },
      },
    }),
  });
  const json = await res.json().catch(() => null);
  if (res.ok && json?.name) {
    return { ok: true, messageId: String(json.name) };
  }
  const errCode = String(json?.error?.details?.[0]?.errorCode || json?.error?.status || '');
  const unregistered =
    res.status === 404 || errCode === 'UNREGISTERED' || errCode === 'INVALID_ARGUMENT';
  return {
    ok: false,
    unregistered,
    error: String(json?.error?.message || `FCM HTTP ${res.status}`),
  };
}

async function sendIdempotentPushToUser(params: {
  adminClient: SupabaseClient;
  bookingId: string;
  recipientUserId: string;
  recipientRole: 'customer' | 'driver' | 'admin';
  eventType:
    | 'new_booking'
    | 'driver_assigned'
    | 'booking_taken'
    | 'booking_cancelled'
    | 'payout_initiated'
    | 'payout_completed'
    | 'payout_failed';
  title: string;
  body: string;
  data: Record<string, string>;
}) {
  // 1. Acquire per-(booking, user, event) lock row to guarantee zero duplicate notifications
  const { data: logRow, error: insertErr } = await params.adminClient
    .from('booking_notifications_log')
    .insert({
      booking_id: params.bookingId,
      recipient_user_id: params.recipientUserId,
      recipient_role: params.recipientRole,
      event_type: params.eventType,
      title: params.title,
      body: params.body,
      payload: params.data,
      delivery_status: 'queued',
    })
    .select('id')
    .maybeSingle();

  if (insertErr || !logRow) {
    // 23505 = already dispatched for this event/recipient
    return { status: 'duplicate_skipped' as const };
  }

  const { data: tokens } = await params.adminClient
    .from('user_push_tokens')
    .select('id, fcm_token')
    .eq('user_id', params.recipientUserId)
    .eq('is_active', true);

  if (!tokens || tokens.length === 0) {
    await params.adminClient
      .from('booking_notifications_log')
      .update({ delivery_status: 'skipped_no_token' })
      .eq('id', logRow.id);
    return { status: 'skipped_no_token' as const };
  }

  const sa = getFcmServiceAccount();
  if (!sa) {
    await params.adminClient
      .from('booking_notifications_log')
      .update({
        delivery_status: 'skipped_unconfigured',
        error_message: 'FIREBASE_SERVICE_ACCOUNT_JSON secret is not configured on Supabase Edge.',
      })
      .eq('id', logRow.id);
    return { status: 'skipped_unconfigured' as const };
  }

  try {
    const accessToken = await getGoogleOAuthAccessToken(sa);
    let sentId: string | null = null;
    let lastErr: string | null = null;

    for (const tk of tokens) {
      const sendRes = await sendSingleFcmMessage({
        sa,
        accessToken,
        fcmToken: String(tk.fcm_token),
        title: params.title,
        body: params.body,
        data: params.data,
      });
      if (sendRes.ok) {
        sentId = sentRes.messageId;
      } else {
        lastErr = sendRes.error;
        if (sendRes.unregistered) {
          await params.adminClient
            .from('user_push_tokens')
            .update({ is_active: false, updated_at: new Date().toISOString() })
            .eq('id', tk.id);
        }
      }
    }

    await params.adminClient
      .from('booking_notifications_log')
      .update({
        delivery_status: sentId ? 'sent' : 'failed',
        provider_message_id: sentId,
        error_message: sentId ? null : (lastErr || 'No valid device token accepted.'),
      })
      .eq('id', logRow.id);

    return { status: sentId ? ('sent' as const) : ('failed' as const), messageId: sentId };
  } catch (err) {
    const msg = err instanceof Error ? err.message : 'FCM dispatch failed.';
    await params.adminClient
      .from('booking_notifications_log')
      .update({ delivery_status: 'failed', error_message: msg })
      .eq('id', logRow.id);
    return { status: 'failed' as const, error: msg };
  }
}

export async function dispatchNewBookingPush(adminClient: SupabaseClient, bookingId: string) {
  const { data: booking } = await adminClient
    .from('bookings')
    .select('id, booking_code, service, pickup_location, drop_location, vehicle_type, car_model, estimated_distance, status, driver_id, service_price_paise, total_bill_paise, payment_method, payment_status')
    .eq('id', bookingId)
    .maybeSingle();

  if (!booking || booking.status !== 'Pending' || booking.driver_id) {
    return { notifiedDrivers: 0, reason: 'Booking is not Pending/unassigned.' };
  }

  const { data: quote } = await adminClient
    .from('booking_price_quotes')
    .select('pickup_lat, pickup_lng, total_amount_paise, driver_share_paise, platform_commission_paise, payment_method, route_distance_meters')
    .eq('booking_id', bookingId)
    .maybeSingle();

  const { data: rejections } = await adminClient
    .from('booking_driver_rejections')
    .select('driver_id')
    .eq('booking_id', bookingId);
  const rejectedSet = new Set((rejections || []).map((r) => String(r.driver_id)));

  // Select strictly approved & online drivers whose user profile is active
  const { data: candidates } = await adminClient
    .from('drivers')
    .select('id, user_id, city, current_lat, current_lng, profiles!inner(account_status, role)')
    .eq('verification_status', 'approved')
    .eq('availability_status', 'online')
    .eq('profiles.account_status', 'active')
    .eq('profiles.role', 'driver');

  const pickupLat = Number(quote?.pickup_lat);
  const pickupLng = Number(quote?.pickup_lng);
  const hasPickupCoords = Number.isFinite(pickupLat) && Number.isFinite(pickupLng);

  const eligible = (candidates || [])
    .filter((d) => !rejectedSet.has(String(d.id)))
    .map((d) => {
      const lat = Number(d.current_lat);
      const lng = Number(d.current_lng);
      const distKm =
        hasPickupCoords && Number.isFinite(lat) && Number.isFinite(lng)
          ? haversineKm(pickupLat, pickupLng, lat, lng)
          : null;
      return { ...d, distKm };
    })
    .filter((d) => d.distKm === null || d.distKm <= DEFAULT_DISPATCH_RADIUS_KM)
    .sort((a, b) => (a.distKm ?? 9999) - (b.distKm ?? 9999));

  const distanceText = booking.estimated_distance || (quote?.route_distance_meters
    ? `${(Number(quote.route_distance_meters) / 1000).toFixed(1)} km`
    : 'N/A');
  const resolvedTotalPaise = booking.total_bill_paise ?? quote?.total_amount_paise ?? null;
  const fareText = resolvedTotalPaise != null
    ? formatInrFromPaise(Number(resolvedTotalPaise))
    : 'Quoted';
  const rawMethod = String(booking.payment_method || quote?.payment_method || 'CASH').toUpperCase();
  const payMode = (rawMethod === 'RAZORPAY' || rawMethod === 'ONLINE') ? 'ONLINE' : 'CASH';

  const title = `New ${payMode} Request • ${booking.booking_code} • Bill ${fareText}`;
  const body =
    `${booking.service} (${booking.vehicle_type} - ${booking.car_model}) · Bill: ${fareText} · Payment: ${payMode}\n` +
    `Pickup: ${booking.pickup_location}\nDrop: ${booking.drop_location}`;

  let dispatchedCount = 0;
  for (const drv of eligible) {
    const res = await sendIdempotentPushToUser({
      adminClient,
      bookingId: booking.id,
      recipientUserId: String(drv.user_id),
      recipientRole: 'driver',
      eventType: 'new_booking',
      title,
      body,
      data: {
        event_type: 'new_booking',
        booking_id: String(booking.id),
        booking_code: String(booking.booking_code),
        pickup_location: String(booking.pickup_location),
        drop_location: String(booking.drop_location),
        distance: String(distanceText),
        estimated_fare: String(fareText),
        payment_method: payMode,
        vehicle_type: String(booking.vehicle_type),
        car_model: String(booking.car_model),
      },
    });
    if (res.status !== 'duplicate_skipped') {
      dispatchedCount += 1;
    }
  }

  return { eligibleCount: eligible.length, notifiedDrivers: dispatchedCount };
}

export async function dispatchBookingAcceptedPush(
  adminClient: SupabaseClient,
  bookingId: string,
) {
  const { data: booking } = await adminClient
    .from('bookings')
    .select('id, booking_code, customer_id, driver_id, pickup_location, drop_location, status')
    .eq('id', bookingId)
    .maybeSingle();

  if (!booking || booking.status !== 'Accepted' || !booking.driver_id) {
    return { customerNotified: false, otherDriversNotified: 0 };
  }

  const { data: assignedDriver } = await adminClient
    .from('drivers')
    .select('id, user_id, vehicle_type, vehicle_number, profiles(full_name)')
    .eq('id', booking.driver_id)
    .maybeSingle();

  const drvProfile = Array.isArray(assignedDriver?.profiles)
    ? assignedDriver?.profiles[0]
    : assignedDriver?.profiles;
  const drvName = (drvProfile as { full_name?: string } | null)?.full_name || 'Assigned Driver';
  const drvVehicle = assignedDriver
    ? `${assignedDriver.vehicle_type} (${assignedDriver.vehicle_number})`
    : 'Tow Truck';

  // 1. Notify Customer that Driver accepted
  await sendIdempotentPushToUser({
    adminClient,
    bookingId: booking.id,
    recipientUserId: String(booking.customer_id),
    recipientRole: 'customer',
    eventType: 'driver_assigned',
    title: `Driver Assigned • ${booking.booking_code}`,
    body: `${drvName} (${drvVehicle}) accepted your towing request and is heading to pickup.`,
    data: {
      event_type: 'driver_assigned',
      booking_id: String(booking.id),
      booking_code: String(booking.booking_code),
      driver_name: drvName,
      driver_vehicle: drvVehicle,
    },
  });

  // 2. Notify competing drivers who received 'new_booking' that this request is taken
  const { data: priorLogs } = await adminClient
    .from('booking_notifications_log')
    .select('recipient_user_id')
    .eq('booking_id', booking.id)
    .eq('recipient_role', 'driver')
    .eq('event_type', 'new_booking');

  const winnerUserId = assignedDriver?.user_id ? String(assignedDriver.user_id) : '';
  let otherCount = 0;
  for (const row of priorLogs || []) {
    const uid = String(row.recipient_user_id);
    if (!uid || uid === winnerUserId) continue;
    const res = await sendIdempotentPushToUser({
      adminClient,
      bookingId: booking.id,
      recipientUserId: uid,
      recipientRole: 'driver',
      eventType: 'booking_taken',
      title: `Booking Claimed • ${booking.booking_code}`,
      body: `Booking ${booking.booking_code} was accepted by another driver and is no longer available.`,
      data: {
        event_type: 'booking_taken',
        booking_id: String(booking.id),
        booking_code: String(booking.booking_code),
      },
    });
    if (res.status !== 'duplicate_skipped') {
      otherCount += 1;
    }
  }

  return { customerNotified: true, otherDriversNotified: otherCount };
}

export async function dispatchDriverPayoutPush(
  adminClient: SupabaseClient,
  params: {
    bookingId: string;
    driverId: string;
    amountPaise: number;
    status: 'initiated' | 'completed' | 'failed';
    bookingCode?: string;
    reason?: string | null;
  },
) {
  const { data: driverRow } = await adminClient
    .from('drivers')
    .select('user_id')
    .eq('id', params.driverId)
    .maybeSingle();

  if (!driverRow?.user_id) {
    return { notified: false };
  }

  const amountLabel = formatInrFromPaise(params.amountPaise);
  const codeLabel = params.bookingCode ? ` (${params.bookingCode})` : '';

  const eventType =
    params.status === 'completed'
      ? ('payout_completed' as const)
      : params.status === 'failed'
        ? ('payout_failed' as const)
        : ('payout_initiated' as const);

  const title =
    params.status === 'completed'
      ? `Money Received • ${amountLabel}`
      : params.status === 'failed'
        ? `Payment Issue • ${amountLabel}`
        : `Payment Processing • ${amountLabel}`;

  const body =
    params.status === 'completed'
      ? `Your payout of ${amountLabel}${codeLabel} has been settled to your verified bank account.`
      : params.status === 'failed'
        ? `Payout of ${amountLabel}${codeLabel} could not be completed${params.reason ? `: ${params.reason}` : '.'}`
        : `Your payout of ${amountLabel}${codeLabel} has been initiated and is being processed.`;

  await sendIdempotentPushToUser({
    adminClient,
    bookingId: params.bookingId,
    recipientUserId: String(driverRow.user_id),
    recipientRole: 'driver',
    eventType,
    title,
    body,
    data: {
      event_type: eventType,
      booking_id: String(params.bookingId),
      ...(params.bookingCode ? { booking_code: params.bookingCode } : {}),
      amount: amountLabel,
      payout_status:
        params.status === 'completed'
          ? 'Paid'
          : params.status === 'failed'
            ? 'Failed'
            : 'Processing',
    },
  });

  return { notified: true, eventType };
}
