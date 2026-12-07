// ============================================================================
// Edge Function: confirm-cash-booking
// Validates unexpired customer-owned Cash quote and atomically creates Pending
// booking + pending_cash payment record.
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import {
  CORS_HEADERS,
  finalizeBookingFromQuote,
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
    const auth = await requireAuthenticatedProfile(req, adminClient, ['customer']);
    if ('error' in auth) return auth.error;

    const body = await req.json().catch(() => ({}));
    const quoteId = String(body?.quoteId || '').trim();
    const acceptedTerms = Boolean(body?.acceptedQuote);
    if (!quoteId || !acceptedTerms) {
      return jsonResponse({ error: 'You must accept the displayed fare quote before booking.' }, 400);
    }

    const { data: settings } = await adminClient
      .from('platform_settings')
      .select('cash_enabled')
      .eq('id', true)
      .maybeSingle();

    if (!settings?.cash_enabled) {
      return jsonResponse({ error: 'Cash payment is currently disabled.' }, 400);
    }

    const { data: quote, error: qErr } = await adminClient
      .from('booking_price_quotes')
      .select('*')
      .eq('id', quoteId)
      .eq('customer_id', auth.profile.id)
      .maybeSingle();

    if (qErr || !quote) {
      return jsonResponse({ error: 'Booking quote not found.' }, 404);
    }
    if (quote.booking_id && quote.quote_status === 'consumed') {
      const booking = await finalizeBookingFromQuote(adminClient, quote, null);
      return jsonResponse({ booking, quote });
    }
    if (!['pending_acceptance', 'accepted'].includes(quote.quote_status)) {
      return jsonResponse({ error: 'This fare quote is no longer valid. Please calculate a fresh quote.' }, 409);
    }
    if (new Date(quote.expires_at).getTime() <= Date.now()) {
      await adminClient
        .from('booking_price_quotes')
        .update({ quote_status: 'expired' })
        .eq('id', quote.id)
        .in('quote_status', ['pending_acceptance', 'accepted']);
      return jsonResponse({ error: 'Your fare quote has expired. Please recalculate your quote.' }, 410);
    }

    const { data: existingPay } = await adminClient
      .from('payments')
      .select('*')
      .eq('quote_id', quote.id)
      .maybeSingle();

    if (existingPay && existingPay.payment_method === 'razorpay') {
      return jsonResponse({ error: 'Online Razorpay payment was already initiated for this quote.' }, 409);
    }

    const { data: lockedQuote, error: acceptErr } = await adminClient
      .from('booking_price_quotes')
      .update({
        payment_method: 'cash',
        quote_status: 'accepted',
        accepted_at: new Date().toISOString(),
      })
      .eq('id', quote.id)
      .in('quote_status', ['pending_acceptance', 'accepted'])
      .select('*')
      .maybeSingle();

    if (acceptErr || !lockedQuote) {
      return jsonResponse({ error: 'Unable to lock quote for booking creation.' }, 409);
    }

    let paymentRow = existingPay;
    if (!paymentRow) {
      const { data: createdPay, error: payErr } = await adminClient
        .from('payments')
        .insert({
          quote_id: lockedQuote.id,
          customer_id: auth.profile.id,
          payment_method: 'cash',
          amount_paise: lockedQuote.total_amount_paise,
          currency: 'INR',
          payment_status: 'pending_cash',
          razorpay_signature_verified: false,
        })
        .select('*')
        .single();
      if (payErr || !createdPay) {
        return jsonResponse({ error: payErr?.message || 'Unable to initialize cash payment record.' }, 500);
      }
      paymentRow = createdPay;
    }

    const booking = await finalizeBookingFromQuote(adminClient, lockedQuote, paymentRow.id);
    return jsonResponse({ booking, payment: { ...paymentRow, booking_id: booking.id }, quote: { ...lockedQuote, booking_id: booking.id, quote_status: 'consumed' } });
  } catch (err) {
    return jsonResponse({ error: err instanceof Error ? err.message : 'Unable to confirm cash booking.' }, 500);
  }
});
