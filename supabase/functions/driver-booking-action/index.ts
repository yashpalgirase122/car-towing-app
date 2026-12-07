// ============================================================================
// Edge Function: driver-booking-action
// Executes atomic database Accept (FOR UPDATE row lock) or Reject as the
// authenticated Driver user JWT, preventing two drivers from accepting the same
// booking simultaneously. Upon acceptance, immediately notifies Customer and
// competing drivers via FCM HTTP v1.
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import { dispatchBookingAcceptedPush } from '../_shared/fcm-v1.ts';
import {
  CORS_HEADERS,
  getServiceSupabaseClient,
  getUserSupabaseClient,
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
    const auth = await requireAuthenticatedProfile(req, adminClient, ['driver']);
    if ('error' in auth) return auth.error;

    const body = await req.json().catch(() => ({}));
    const action = String(body?.action || '').trim();
    const bookingId = String(body?.bookingId || '').trim();
    const reason = body?.reason ? String(body.reason).trim() : null;

    if (!bookingId || !['accept', 'reject'].includes(action)) {
      return jsonResponse({ error: 'Valid action (accept|reject) and bookingId are required.' }, 400);
    }

    const userClient = getUserSupabaseClient(req);

    if (action === 'accept') {
      const { data, error } = await userClient.rpc('accept_booking', {
        p_booking_id: bookingId,
      });
      if (error || !data) {
        const msg = error?.message || 'Booking is no longer Pending or was already accepted by another driver.';
        const conflict = msg.toLowerCase().includes('another driver') || msg.toLowerCase().includes('longer pending');
        return jsonResponse({ error: msg, conflict }, conflict ? 409 : 400);
      }

      let notificationSummary: Record<string, unknown> = {};
      try {
        notificationSummary = await dispatchBookingAcceptedPush(adminClient, bookingId);
      } catch {
        // Notification failure must not roll back accepted booking
      }

      return jsonResponse({ ok: true, booking: data, notifications: notificationSummary });
    }

    const { data: rejData, error: rejErr } = await userClient.rpc('reject_booking', {
      p_booking_id: bookingId,
      p_reason: reason,
    });
    if (rejErr) {
      return jsonResponse({ error: rejErr.message || 'Unable to reject booking.' }, 400);
    }
    return jsonResponse({ ok: true, rejection: rejData });
  } catch (err) {
    return jsonResponse(
      { error: err instanceof Error ? err.message : 'Driver booking action failed.' },
      500,
    );
  }
});
