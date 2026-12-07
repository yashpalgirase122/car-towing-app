// ============================================================================
// Edge Function: create-razorpay-order (TEST MODE ONLY)
// Creates a Razorpay Test Mode order from an unexpired, customer-accepted quote.
// Never sends RAZORPAY_KEY_SECRET to browser; returns only public test keyId.
// ============================================================================

import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import {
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
    const auth = await requireAuthenticatedProfile(req, adminClient, ['customer']);
    if ('error' in auth) return auth.error;

    const rzpCheck = getRazorpayTestEnv(false);
    if (!rzpCheck.configured) {
      return jsonResponse(
        {
          error: rzpCheck.liveKeyBlocked
            ? rzpCheck.reason
            : 'Online payment is temporarily unavailable. Please use Cash payment or try again later.',
          code: 'RAZORPAY_UNAVAILABLE',
        },
        503,
      );
    }

    const { data: settings } = await adminClient
      .from('platform_settings')
      .select('razorpay_enabled')
      .eq('id', true)
      .maybeSingle();

    if (!settings?.razorpay_enabled) {
      return jsonResponse({ error: 'Online payment is currently unavailable.', code: 'RAZORPAY_DISABLED' }, 503);
    }

    const body = await req.json().catch(() => ({}));
    const quoteId = String(body?.quoteId || '').trim();
    const acceptedQuote = Boolean(body?.acceptedQuote);
    if (!quoteId || !acceptedQuote) {
      return jsonResponse({ error: 'Please review and accept the fare quote before continuing to payment.' }, 400);
    }

    const { data: quote, error: qErr } = await adminClient
      .from('booking_price_quotes')
      .select('*')
      .eq('id', quoteId)
      .eq('customer_id', auth.profile.id)
      .maybeSingle();

    if (qErr || !quote) {
      return jsonResponse({ error: 'Fare quote not found.' }, 404);
    }
    if (!['pending_acceptance', 'accepted'].includes(quote.quote_status)) {
      return jsonResponse({ error: 'This fare quote has already been used or cancelled.' }, 409);
    }
    if (new Date(quote.expires_at).getTime() <= Date.now()) {
      await adminClient
        .from('booking_price_quotes')
        .update({ quote_status: 'expired' })
        .eq('id', quote.id)
        .in('quote_status', ['pending_acceptance', 'accepted']);
      return jsonResponse({ error: 'Your fare quote expired. Please recalculate before paying.' }, 410);
    }

    // Check existing payment first (never convert an already-confirmed cash booking into Razorpay)
    const { data: existingPay } = await adminClient
      .from('payments')
      .select('*')
      .eq('quote_id', quote.id)
      .maybeSingle();

    if (existingPay?.payment_method === 'cash') {
      return jsonResponse({ error: 'This quote was already confirmed as Cash booking.', code: 'ALREADY_CONFIRMED_CASH' }, 409);
    }

    // Bind payment_method = 'razorpay' & mark explicit customer acceptance timestamp
    await adminClient
      .from('booking_price_quotes')
      .update({
        payment_method: 'razorpay',
        quote_status: 'accepted',
        accepted_at: quote.accepted_at || new Date().toISOString(),
      })
      .eq('id', quote.id)
      .in('quote_status', ['pending_acceptance', 'accepted']);

    if (existingPay) {
      if (existingPay.payment_status === 'captured') {
        return jsonResponse({ error: 'This quote has already been paid.', code: 'ALREADY_PAID' }, 409);
      }
      if (existingPay.payment_status === 'created' && existingPay.razorpay_order_id) {
        return jsonResponse({
          quoteId: quote.id,
          paymentId: existingPay.id,
          keyId: rzpCheck.keyId,
          orderId: existingPay.razorpay_order_id,
          amountPaise: existingPay.amount_paise,
          currency: 'INR',
          testMode: true,
        });
      }
    }

    // Call Razorpay Orders API (amount comes strictly from DB quote.total_amount_paise)
    const authHeader = `Basic ${btoa(`${rzpCheck.keyId}:${rzpCheck.keySecret}`)}`;
    const receipt = `cta_${quote.id.replace(/-/g, '').slice(0, 32)}`;
    const rzpRes = await fetch('https://api.razorpay.com/v1/orders', {
      method: 'POST',
      headers: {
        Authorization: authHeader,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        amount: quote.total_amount_paise,
        currency: 'INR',
        receipt,
        notes: {
          quote_id: quote.id,
          customer_id: auth.profile.id,
          service: quote.service_name_snapshot,
          vehicle_category: quote.vehicle_category,
          environment: 'test_mode',
        },
      }),
    });

    const rzpData = await rzpRes.json().catch(() => null);
    if (!rzpRes.ok || !rzpData?.id) {
      return jsonResponse({ error: 'Unable to initiate online payment order right now. Please try again.' }, 502);
    }

    const paymentPayload = {
      quote_id: quote.id,
      customer_id: auth.profile.id,
      payment_method: 'razorpay',
      amount_paise: quote.total_amount_paise,
      currency: 'INR',
      payment_status: 'created',
      razorpay_order_id: rzpData.id,
      razorpay_signature_verified: false,
      failure_reason: null,
      updated_at: new Date().toISOString(),
    };

    const { data: savedPay, error: payErr } = existingPay
      ? await adminClient.from('payments').update(paymentPayload).eq('id', existingPay.id).select('*').single()
      : await adminClient.from('payments').insert(paymentPayload).select('*').single();

    if (payErr || !savedPay) {
      return jsonResponse({ error: 'Unable to record payment order.' }, 500);
    }

    return jsonResponse({
      quoteId: quote.id,
      paymentId: savedPay.id,
      keyId: rzpCheck.keyId,
      orderId: rzpData.id,
      amountPaise: savedPay.amount_paise,
      currency: 'INR',
      testMode: true,
    });
  } catch (err) {
    return jsonResponse({ error: err instanceof Error ? err.message : 'Unable to create payment order.' }, 500);
  }
});
