// ============================================================================
// Edge Function: dispatch-booking-notifications
// Authorized dispatcher to send FCM v1 push notifications for booking events
// ('new_booking' | 'booking_accepted') with duplicate & eligibility safeguards.
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import { dispatchBookingAcceptedPush, dispatchNewBookingPush } from '../_shared/fcm-v1.ts';
import {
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
    const auth = await requireAuthenticatedProfile(req, adminClient, ['customer', 'driver', 'admin']);
    if ('error' in auth) return auth.error;

    const body = await req.json().catch(() => ({}));
    const bookingId = String(body?.bookingId || '').trim();
    const eventType = String(body?.eventType || 'new_booking').trim();
    if (!bookingId) {
      return jsonResponse({ error: 'bookingId is required.' }, 400);
    }

    const { data: booking } = await adminClient
      .from('bookings')
      .select('id, customer_id, driver_id, status')
      .eq('id', bookingId)
      .maybeSingle();
    if (!booking) {
      return jsonResponse({ error: 'Booking not found.' }, 404);
    }

    if (eventType === 'new_booking') {
      if (auth.profile.role !== 'admin' && booking.customer_id !== auth.profile.id) {
        return jsonResponse({ error: 'Not authorized to dispatch notifications for this booking.' }, 403);
      }
      const res = await dispatchNewBookingPush(adminClient, bookingId);
      return jsonResponse({ ok: true, eventType, ...res });
    }

    if (eventType === 'booking_accepted') {
      if (auth.profile.role === 'driver') {
        const { data: drv } = await adminClient
          .from('drivers')
          .select('id')
          .eq('user_id', auth.profile.id)
          .maybeSingle();
        if (!drv || drv.id !== booking.driver_id) {
          return jsonResponse({ error: 'Only the assigned driver or admin can broadcast assignment.' }, 403);
        }
      } else if (auth.profile.role !== 'admin') {
        return jsonResponse({ error: 'Not authorized.' }, 403);
      }
      const res = await dispatchBookingAcceptedPush(adminClient, bookingId);
      return jsonResponse({ ok: true, eventType, ...res });
    }

    return jsonResponse({ error: `Unsupported eventType "${eventType}".` }, 400);
  } catch (err) {
    return jsonResponse(
      { error: err instanceof Error ? err.message : 'Notification dispatch failed.' },
      500,
    );
  }
});
