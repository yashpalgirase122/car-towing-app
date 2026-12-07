/**
 * CAR TOWING APP - Official Supabase JS Client Integration Layer
 * ---------------------------------------------------------------------------
 * Uses the official @supabase/supabase-js v2 client when `window.CAR_TOWING_CONFIG`
 * sets `mode: 'supabase'` with valid public Project URL + anon/publishable key.
 * Falls back cleanly to Demo Mode otherwise.
 *
 * Security rules:
 * - Never embeds or accepts `service_role`, `sb_secret_`, or DB passwords.
 * - Maps exclusively to verified tables, columns, and RPCs in `supabase/schema.sql`.
 */
(() => {
  'use strict';

  const PENDING_DRIVER_KEY = 'carTowingPendingDriverDetails_v1';
  let cachedClient = null;
  let cachedKeySignature = '';
  let lastAuthDiagnostic = null;

  function recordAuthDiagnostic(operation, err) {
    if (!err) {
      lastAuthDiagnostic = null;
      return;
    }
    const rawMsg = String(err.message || err.error_description || 'Authentication request failed.');
    lastAuthDiagnostic = Object.freeze({
      operation,
      status: err.status ?? null,
      code: err.code || null,
      message: rawMsg.replace(/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/g, '<redacted-token>'),
      timestamp: new Date().toISOString(),
    });
  }

  function getLastAuthError() {
    return lastAuthDiagnostic;
  }

  function decodeJwtPayload(token) {
    try {
      const parts = String(token || '').split('.');
      if (parts.length !== 3) return null;
      const base64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
      const padded = base64 + '='.repeat((4 - (base64.length % 4)) % 4);
      const json = atob(padded);
      return JSON.parse(json);
    } catch {
      return null;
    }
  }

  function validatePublicConfig(cfg) {
    if (!cfg || typeof cfg !== 'object') {
      return { valid: false, reason: 'Missing window.CAR_TOWING_CONFIG.' };
    }
    if (cfg.mode !== 'supabase') {
      return { valid: false, reason: 'Config mode is set to demo.' };
    }

    const url = String(cfg.supabaseUrl || '').trim();
    const key = String(cfg.supabaseAnonKey || '').trim();

    if (!url || url.includes('YOUR_PROJECT_REF')) {
      return { valid: false, reason: 'Supabase Project URL placeholder has not been replaced.' };
    }
    if (!/^https:\/\/[a-z0-9-]+\.supabase\.co\/?$/i.test(url) && !/^https?:\/\//i.test(url)) {
      return { valid: false, reason: 'Invalid Supabase Project URL format.' };
    }
    if (!key || key.includes('YOUR_SUPABASE_PUBLIC_ANON_KEY')) {
      return { valid: false, reason: 'Supabase public anon/publishable key placeholder has not been replaced.' };
    }
    if (/^sb_secret_/i.test(key) || key.toLowerCase().includes('service_role')) {
      return { valid: false, error: 'Refused secret/service_role key in browser configuration. Use only the public anon or publishable key.' };
    }

    const jwtPayload = decodeJwtPayload(key);
    if (jwtPayload && jwtPayload.role === 'service_role') {
      return { valid: false, error: 'Refused JWT with service_role claim in frontend config. Use only the public anon key.' };
    }

    if (!window.supabase || typeof window.supabase.createClient !== 'function') {
      return { valid: false, error: 'Official @supabase/supabase-js client failed to load. Check internet connection or switch mode to demo.' };
    }

    return { valid: true, url: url.replace(/\/$/, ''), key };
  }

  function getClient() {
    const check = validatePublicConfig(window.CAR_TOWING_CONFIG);
    if (!check.valid) {
      if (check.error) throw new Error(check.error);
      return null;
    }
    const sig = `${check.url}::${check.key.slice(0, 12)}`;
    if (!cachedClient || cachedKeySignature !== sig) {
      cachedClient = window.supabase.createClient(check.url, check.key, {
        auth: {
          persistSession: true,
          autoRefreshToken: true,
          detectSessionInUrl: false,
        },
      });
      cachedKeySignature = sig;
    }
    return cachedClient;
  }

  function isLiveEnabled() {
    const check = validatePublicConfig(window.CAR_TOWING_CONFIG);
    return check.valid;
  }

  function getConfigProblem() {
    const cfg = window.CAR_TOWING_CONFIG;
    if (!cfg || cfg.mode !== 'supabase') return null;
    const check = validatePublicConfig(cfg);
    return check.error || check.reason || null;
  }

  function getAdapter() {
    if (!window.CarTowingSupabaseAdapter || !window.CarTowingSupabaseAdapter.mapping) {
      throw new Error('CarTowingSupabaseAdapter is not loaded.');
    }
    return window.CarTowingSupabaseAdapter.mapping;
  }

  function isMissingRelationError(err) {
    if (!err) return false;
    const code = String(err.code || '').toUpperCase();
    const msg = String(err.message || '').toLowerCase();
    return code === '42P01' || code === 'PGRST205' || msg.includes('does not exist') || msg.includes('schema cache');
  }

  async function invokeEdgeFunction(functionName, payload = {}) {
    const client = getClient();
    const cfgCheck = validatePublicConfig(window.CAR_TOWING_CONFIG);
    if (!client || !cfgCheck.valid) {
      const err = new Error('Service temporarily unavailable. Please try again later.');
      err.code = 'BACKEND_UNAVAILABLE';
      throw err;
    }

    const { data: sessionData } = await client.auth.getSession();
    const token = sessionData?.session?.access_token;
    if (!token) {
      const err = new Error('Please sign in to continue.');
      err.code = 'UNAUTHENTICATED';
      throw err;
    }

    const url = `${cfgCheck.url}/functions/v1/${encodeURIComponent(functionName)}`;
    const res = await fetch(url, {
      method: 'POST',
      headers: {
        apikey: cfgCheck.key,
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(payload || {}),
    });

    const json = await res.json().catch(() => null);
    if (!res.ok) {
      const err = new Error(json?.error || 'Service temporarily unavailable. Please try again later.');
      err.status = res.status;
      err.code = json?.code || `HTTP_${res.status}`;
      if (json?.capabilities) err.capabilities = json.capabilities;
      throw err;
    }
    return json || {};
  }

  function savePendingDriverDetails(details) {
    try {
      sessionStorage.setItem(PENDING_DRIVER_KEY, JSON.stringify(details));
    } catch {
      // Ignore storage errors
    }
  }

  function consumePendingDriverDetails() {
    try {
      const raw = sessionStorage.getItem(PENDING_DRIVER_KEY);
      if (!raw) return null;
      sessionStorage.removeItem(PENDING_DRIVER_KEY);
      return JSON.parse(raw);
    } catch {
      return null;
    }
  }

  function clearPendingDriverDetails() {
    try {
      sessionStorage.removeItem(PENDING_DRIVER_KEY);
    } catch {
      // Ignore storage errors
    }
  }

  function isRateLimitError(err) {
    if (!err) return false;
    const code = String(err.code || '').toLowerCase();
    const msg = String(err.message || err.error_description || '').toLowerCase();
    return (
      err.status === 429 ||
      code === 'over_email_send_rate_limit' ||
      code === 'over_request_rate_limit' ||
      msg.includes('rate limit') ||
      msg.includes('too many requests') ||
      msg.includes('only request this after')
    );
  }

  function extractRateLimitCooldownSeconds(err) {
    const msg = String(err?.message || err?.error_description || '');
    const match = msg.match(/after\s+(\d+)\s+second/i);
    if (!match) return 60;
    const secs = Number(match[1]);
    if (!Number.isFinite(secs) || secs <= 0) return 60;
    return Math.min(Math.max(secs, 15), 180);
  }

  function formatSupabaseError(err, fallback = 'Service temporarily unavailable. Please try again later.') {
    if (!err) return fallback;
    if (isRateLimitError(err)) {
      return 'Too many requests. Please wait a moment before trying again.';
    }
    const msg = String(err.message || err.error_description || fallback);
    const lowerMsg = msg.toLowerCase();
    const code = String(err.code || '').toLowerCase();
    if (
      code === 'email_not_confirmed' ||
      lowerMsg.includes('email not confirmed')
    ) {
      return 'Your email address is not confirmed yet. Please confirm it using the verification link sent to your inbox.';
    }
    if (
      code === 'invalid_credentials' ||
      lowerMsg.includes('invalid login credentials')
    ) {
      return 'Invalid email or password. Please check your credentials and try again.';
    }
    if (
      code === 'user_already_exists' ||
      code === 'email_exists' ||
      lowerMsg.includes('user already registered') ||
      lowerMsg.includes('already been registered') ||
      lowerMsg.includes('email address is already')
    ) {
      return 'An account with this email address already exists. Please sign in instead.';
    }
    if (msg.includes('profiles_phone_key') || (err.code === '23505' && lowerMsg.includes('phone'))) {
      return 'This mobile number is already registered with another account.';
    }
    if (code === 'weak_password' || lowerMsg.includes('password should be at least')) {
      return 'Password does not meet minimum security requirements (at least 6 characters).';
    }
    if (msg.includes('booking_driver_rejections_booking_id_driver_id_key')) {
      return 'You have already rejected this booking.';
    }
    if (err.code === '42501' || lowerMsg.includes('row-level security')) {
      return 'You do not have permission to perform this action.';
    }
    if (
      err.status >= 500 ||
      lowerMsg.includes('failed to fetch') ||
      lowerMsg.includes('networkerror') ||
      lowerMsg.includes('load failed') ||
      lowerMsg.includes('network request failed') ||
      lowerMsg.includes('fetcherror') ||
      lowerMsg.includes('supabase') ||
      lowerMsg.includes('postgres') ||
      lowerMsg.includes('pgrst') ||
      lowerMsg.includes('schema cache') ||
      lowerMsg.includes('relation "') ||
      lowerMsg.includes('service_role')
    ) {
      return 'Service temporarily unavailable. Please try again later.';
    }
    return msg;
  }

  function throwFormattedSignUpError(err) {
    const rawMsg = String(err?.message || '').toLowerCase();
    if (rawMsg.includes('database error saving new user')) {
      throw new Error('Unable to register with this mobile number or email. If this mobile number is already registered with another account, please use a different mobile number.');
    }
    throw err;
  }

  function subscribeAuthChanges(callback) {
    const client = getClient();
    if (!client || typeof callback !== 'function') {
      return { unsubscribe() {} };
    }
    const { data } = client.auth.onAuthStateChange((event, session) => {
      callback(event, session);
    });
    return {
      unsubscribe() {
        try {
          data?.subscription?.unsubscribe();
        } catch {
          // Ignore unsubscribe errors
        }
      },
    };
  }

  async function fetchOwnProfile(client, userId) {
    const { data, error } = await client
      .from('profiles')
      .select('id, full_name, phone, email, role, account_status, created_at')
      .eq('id', userId)
      .maybeSingle();

    if (error) throw error;
    return data;
  }

  async function fetchOwnDriver(client, userId) {
    const { data, error } = await client
      .from('drivers')
      .select('id, user_id, city, vehicle_type, vehicle_number, vehicle_capacity, photo_url, availability_status, verification_status, created_at')
      .eq('user_id', userId)
      .maybeSingle();

    if (error) throw error;
    return data;
  }

  async function getSessionContext() {
    const client = getClient();
    if (!client) return null;

    const { data: sessionData, error: sessionErr } = await client.auth.getSession();
    if (sessionErr) throw sessionErr;
    const user = sessionData?.session?.user || null;
    if (!user) return { user: null, profile: null, driver: null };

    const profile = await fetchOwnProfile(client, user.id);
    if (!profile) {
      return { user, profile: null, driver: null };
    }
    if (profile.account_status !== 'active') {
      await client.auth.signOut();
      return { user: null, profile: null, driver: null, suspended: true };
    }

    let driver = null;
    if (profile.role === 'driver') {
      driver = await fetchOwnDriver(client, user.id);
      if (!driver) {
        const pending = consumePendingDriverDetails();
        if (pending && pending.email && pending.email.toLowerCase() === String(user.email || '').toLowerCase()) {
          driver = await insertDriverRecord(client, user.id, pending);
        }
      }
    }

    return { user, profile, driver };
  }

  async function insertDriverRecord(client, userId, details) {
    const adapter = getAdapter();
    const row = adapter.drivers.toRow(details, userId);
    const { data, error } = await client
      .from('drivers')
      .insert(row)
      .select('id, user_id, city, vehicle_type, vehicle_number, vehicle_capacity, photo_url, availability_status, verification_status, created_at')
      .single();

    if (error) throw error;
    return data;
  }

  async function registerCustomer({ fullName, mobile, email, password }) {
    const client = getClient();
    const { data, error } = await client.auth.signUp({
      email,
      password,
      options: {
        data: {
          full_name: fullName,
          phone: mobile,
          role: 'customer',
        },
      },
    });
    if (error) {
      recordAuthDiagnostic('registerCustomer', error);
      throwFormattedSignUpError(error);
    }
    recordAuthDiagnostic('registerCustomer', null);

    if (!data.session || !data.user) {
      return { needsEmailConfirmation: true, email };
    }

    const profile = await fetchOwnProfile(client, data.user.id);
    if (!profile) {
      await client.auth.signOut();
      throw new Error('Your account was created, but your profile could not be loaded. Please try signing in.');
    }
    if (profile.account_status !== 'active') {
      await client.auth.signOut();
      throw new Error('This account is suspended.');
    }
    return { needsEmailConfirmation: false, user: data.user, profile };
  }

  async function resendConfirmationEmail(email) {
    const client = getClient();
    if (!client) {
      throw new Error('Service temporarily unavailable. Please try again later.');
    }
    const cleanEmail = String(email || '').trim();
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(cleanEmail)) {
      throw new Error('Please enter a valid email address.');
    }
    const { error } = await client.auth.resend({
      type: 'signup',
      email: cleanEmail,
    });
    if (error) {
      recordAuthDiagnostic('resendConfirmationEmail', error);
      throw error;
    }
    recordAuthDiagnostic('resendConfirmationEmail', null);
    return true;
  }

  async function registerDriver(details) {
    const client = getClient();
    const { data, error } = await client.auth.signUp({
      email: details.email,
      password: details.password,
      options: {
        data: {
          full_name: details.fullName,
          phone: details.mobile,
          role: 'driver',
        },
      },
    });
    if (error) {
      recordAuthDiagnostic('registerDriver', error);
      throwFormattedSignUpError(error);
    }
    recordAuthDiagnostic('registerDriver', null);

    const safeDetails = {
      city: details.city,
      vehicleType: details.vehicleType,
      vehiclePlate: details.vehiclePlate,
      vehicleCapacity: details.vehicleCapacity,
      photoLabel: details.photoLabel || '',
      email: details.email,
    };

    if (!data.session || !data.user) {
      savePendingDriverDetails(safeDetails);
      return { needsEmailConfirmation: true, email: details.email };
    }

    const profile = await fetchOwnProfile(client, data.user.id);
    if (!profile) {
      await client.auth.signOut();
      throw new Error('Your driver account was created, but your profile could not be loaded. Please try signing in.');
    }
    const driver = await insertDriverRecord(client, data.user.id, safeDetails);
    return { needsEmailConfirmation: false, user: data.user, profile, driver };
  }

  async function completeDriverProfile(userId, details) {
    const client = getClient();
    return insertDriverRecord(client, userId, details);
  }

  async function signInWithRole({ email, password, expectedRole }) {
    const client = getClient();
    recordAuthDiagnostic('signInWithPassword', null);
    const { data, error } = await client.auth.signInWithPassword({ email, password });
    if (error) {
      recordAuthDiagnostic('signInWithPassword', error);
      throw error;
    }

    const user = data.user;
    const profile = await fetchOwnProfile(client, user.id);
    if (!profile) {
      await client.auth.signOut();
      throw new Error('Account profile could not be loaded. Please contact support.');
    }

    if (profile.account_status !== 'active') {
      await client.auth.signOut();
      throw new Error('This account has been suspended by an administrator.');
    }

    if (profile.role !== expectedRole) {
      await client.auth.signOut();
      throw new Error(`This account belongs to the "${profile.role}" role. Switch to the ${profile.role} login tab.`);
    }

    let driver = null;
    if (expectedRole === 'driver') {
      driver = await fetchOwnDriver(client, user.id);
      if (!driver) {
        const pending = consumePendingDriverDetails();
        if (pending && pending.email && pending.email.toLowerCase() === String(user.email || '').toLowerCase()) {
          driver = await insertDriverRecord(client, user.id, pending);
        }
      }
    }

    return { user, profile, driver };
  }

  async function sendPasswordReset(email) {
    const client = getClient();
    const { error } = await client.auth.resetPasswordForEmail(email);
    if (error) throw error;
    return true;
  }

  async function signOut() {
    clearPendingDriverDetails();
    const client = getClient();
    if (!client) return;
    const { error } = await client.auth.signOut();
    if (error) throw error;
  }

  async function fetchServices() {
    const client = getClient();
    if (!client) return [];
    const { data, error } = await client
      .from('services')
      .select('id, service_name, description, eta_label, is_active, created_at')
      .order('created_at', { ascending: true });

    if (error) throw error;
    const adapter = getAdapter();
    return (data || []).map((row) => adapter.services.fromRow(row));
  }

  async function fetchActiveServicePricing() {
    const client = getClient();
    if (!client) return [];
    const { data, error } = await client
      .from('service_pricing')
      .select('*')
      .eq('is_active', true)
      .order('effective_from', { ascending: false });
    if (error) return [];
    const adapter = getAdapter();
    return (data || []).map((r) => adapter.servicePricing.fromRow(r));
  }

  async function fetchCustomerData(userId) {
    const client = getClient();
    const adapter = getAdapter();

    const [services, pricing, bookingsRes] = await Promise.all([
      fetchServices(),
      fetchActiveServicePricing(),
      client
        .from('bookings')
        .select('*')
        .eq('customer_id', userId)
        .order('created_at', { ascending: false }),
    ]);

    if (bookingsRes.error) throw bookingsRes.error;
    const bookingRows = bookingsRes.data || [];

    const driverIds = [...new Set(bookingRows.map((b) => b.driver_id).filter(Boolean))];
    const bookingUuids = bookingRows.map((b) => b.id);

    let driverMap = new Map();
    if (driverIds.length > 0) {
      const { data: drvRows, error: drvErr } = await client
        .from('drivers')
        .select('id, city, vehicle_type, vehicle_number, vehicle_capacity, verification_status')
        .in('id', driverIds);
      if (drvErr) throw drvErr;
      (drvRows || []).forEach((d) => driverMap.set(d.id, d));
    }

    let historyByBooking = new Map();
    if (bookingUuids.length > 0) {
      const { data: histRows, error: histErr } = await client
        .from('booking_status_history')
        .select('id, booking_id, previous_status, new_status, changed_by, changed_by_role, note, changed_at')
        .in('booking_id', bookingUuids)
        .order('changed_at', { ascending: true });
      if (histErr) throw histErr;
      (histRows || []).forEach((h) => {
        const mapped = adapter.bookingStatusHistory.fromRow(h);
        const list = historyByBooking.get(h.booking_id) || [];
        list.push(mapped);
        historyByBooking.set(h.booking_id, list);
      });
    }

    let quotesByBooking = new Map();
    let paymentsByBooking = new Map();
    if (bookingUuids.length > 0) {
      try {
        const [qRes, pRes] = await Promise.all([
          client.from('booking_price_quotes').select('*').in('booking_id', bookingUuids),
          client.from('payments').select('*').in('booking_id', bookingUuids),
        ]);
        if (!qRes.error && Array.isArray(qRes.data)) {
          qRes.data.forEach((q) => quotesByBooking.set(q.booking_id, adapter.bookingPriceQuotes.fromRow(q)));
        }
        if (!pRes.error && Array.isArray(pRes.data)) {
          pRes.data.forEach((p) => paymentsByBooking.set(p.booking_id, adapter.payments.fromRow(p)));
        }
      } catch {
        // Optional pricing/payments tables may not exist until migration is applied
      }
    }

    const bookings = bookingRows.map((row) => {
      const base = adapter.bookings.fromRow(row);
      const drv = row.driver_id ? driverMap.get(row.driver_id) : null;
      return {
        ...base,
        driverVehicle: drv ? `${drv.vehicle_type} • ${drv.vehicle_number}` : null,
        driverName: drv ? `Verified Partner (${drv.city})` : null,
        history: historyByBooking.get(row.id) || [],
        quote: quotesByBooking.get(row.id) || null,
        payment: paymentsByBooking.get(row.id) || null,
      };
    });

    return { services, pricing, bookings };
  }

  async function fetchPaymentCapabilities() {
    try {
      const res = await invokeEdgeFunction('calculate-quote', { action: 'capabilities' });
      return res;
    } catch (err) {
      return {
        capabilities: {
          cashAvailable: false,
          onlineAvailable: false,
          testModeOnly: true,
          onlineUnavailableReason: 'Online payment is temporarily unavailable.',
        },
        unavailableError: err?.message || 'Pricing service unavailable.',
      };
    }
  }

  async function calculateBookingQuote(payload) {
    return invokeEdgeFunction('calculate-quote', payload);
  }

  async function confirmCashBooking({ quoteId, acceptedQuote }) {
    return invokeEdgeFunction('confirm-cash-booking', { quoteId, acceptedQuote: Boolean(acceptedQuote) });
  }

  async function createRazorpayOrder({ quoteId, acceptedQuote }) {
    return invokeEdgeFunction('create-razorpay-order', { quoteId, acceptedQuote: Boolean(acceptedQuote) });
  }

  async function verifyRazorpayPayment({ quoteId, razorpay_order_id, razorpay_payment_id, razorpay_signature }) {
    return invokeEdgeFunction('verify-razorpay-payment', {
      quoteId,
      razorpay_order_id,
      razorpay_payment_id,
      razorpay_signature,
    });
  }

  async function createBookingWithBill({ serviceId, vehicleType, carModel, pickup, drop, distance = null, paymentMethod = 'CASH' }) {
    const client = getClient();
    const { data, error } = await client.rpc('create_booking_with_bill', {
      p_service_id: serviceId,
      p_vehicle_type: vehicleType,
      p_car_model: carModel,
      p_pickup_location: pickup,
      p_drop_location: drop,
      p_estimated_distance: distance || null,
      p_payment_method: String(paymentMethod || 'CASH').trim().toUpperCase(),
    });
    if (error) throw error;
    return getAdapter().bookings.fromRow(data);
  }

  async function createBooking({ customerId, serviceId, service, pickup, drop, vehicleType, carModel, distance = null }) {
    const client = getClient();
    const { data, error } = await client
      .from('bookings')
      .insert({
        customer_id: customerId,
        service_id: serviceId || null,
        service,
        pickup_location: pickup,
        drop_location: drop,
        vehicle_type: vehicleType,
        car_model: carModel,
        estimated_distance: distance || null,
        status: 'Pending',
      })
      .select('id, booking_code, customer_id, driver_id, service_id, service, pickup_location, drop_location, vehicle_type, car_model, estimated_distance, status, created_at, updated_at')
      .single();

    if (error) throw error;
    return getAdapter().bookings.fromRow(data);
  }

  async function cancelBooking(bookingUuid) {
    const client = getClient();
    const { data, error } = await client
      .from('bookings')
      .update({ status: 'Cancelled' })
      .eq('id', bookingUuid)
      .select('id, booking_code, customer_id, driver_id, service_id, service, pickup_location, drop_location, vehicle_type, car_model, estimated_distance, status, created_at, updated_at')
      .single();

    if (error) throw error;
    return getAdapter().bookings.fromRow(data);
  }

  async function updateCustomerProfile(userId, { fullName, mobile, email }) {
    const client = getClient();
    const adapter = getAdapter();
    const patch = adapter.profiles.toSelfUpdateRow({ fullName, mobile, email });
    const { data, error } = await client
      .from('profiles')
      .update(patch)
      .eq('id', userId)
      .select('id, full_name, phone, email, role, account_status, created_at')
      .single();

    if (error) throw error;
    return data;
  }

  async function fetchDriverData(driverRow) {
    const client = getClient();
    const adapter = getAdapter();

    if (!driverRow) {
      return { bookings: [], rejections: [] };
    }

    const [bookingsRes, rejRes] = await Promise.all([
      client
        .from('bookings')
        .select('*')
        .order('created_at', { ascending: false }),
      client
        .from('booking_driver_rejections')
        .select('id, booking_id, driver_id, rejection_reason, rejected_at')
        .eq('driver_id', driverRow.id)
        .order('rejected_at', { ascending: false }),
    ]);

    if (bookingsRes.error) throw bookingsRes.error;
    if (rejRes.error) throw rejRes.error;

    const bookings = (bookingsRes.data || []).map((row) => adapter.bookings.fromRow(row));
    const rejections = (rejRes.data || []).map((row) => adapter.bookingDriverRejections.fromRow(row));

    const assignedUuids = bookings.filter((b) => b.driverId === driverRow.id).map((b) => b.uuid);
    if (assignedUuids.length > 0) {
      const { data: histRows, error: histErr } = await client
        .from('booking_status_history')
        .select('id, booking_id, previous_status, new_status, changed_by, changed_by_role, note, changed_at')
        .in('booking_id', assignedUuids)
        .order('changed_at', { ascending: true });
      if (histErr) throw histErr;

      const histMap = new Map();
      (histRows || []).forEach((h) => {
        const arr = histMap.get(h.booking_id) || [];
        arr.push(adapter.bookingStatusHistory.fromRow(h));
        histMap.set(h.booking_id, arr);
      });
      bookings.forEach((b) => {
        b.history = histMap.get(b.uuid) || [];
      });
    }

    let earnings = [];
    let payments = [];
    let quotesByBooking = new Map();
    let paymentsByBooking = new Map();
    try {
      const [earnRes, payRes, qRes] = await Promise.all([
        client
          .from('driver_earnings')
          .select('*')
          .eq('driver_id', driverRow.id)
          .order('created_at', { ascending: false }),
        client
          .from('payments')
          .select('*')
          .eq('driver_id', driverRow.id)
          .order('created_at', { ascending: false }),
        assignedUuids.length > 0
          ? client.from('booking_price_quotes').select('*').in('booking_id', assignedUuids)
          : Promise.resolve({ data: [], error: null }),
      ]);
      if (!earnRes.error && Array.isArray(earnRes.data)) {
        earnings = earnRes.data.map((r) => adapter.driverEarnings.fromRow(r));
      }
      if (!payRes.error && Array.isArray(payRes.data)) {
        payments = payRes.data.map((r) => adapter.payments.fromRow(r));
        payments.forEach((p) => {
          if (p.bookingId) paymentsByBooking.set(p.bookingId, p);
        });
      }
      if (!qRes.error && Array.isArray(qRes.data)) {
        qRes.data.forEach((q) => {
          if (q.booking_id) quotesByBooking.set(q.booking_id, adapter.bookingPriceQuotes.fromRow(q));
        });
      }
      bookings.forEach((b) => {
        b.quote = quotesByBooking.get(b.uuid) || null;
        b.payment = paymentsByBooking.get(b.uuid) || null;
      });
    } catch {
      // Optional pricing/earnings tables may not exist until migration is applied
    }

    return { bookings, rejections, earnings, payments };
  }

  // Inspected supabase/schema.sql: public.drivers has no current_lat/current_lng/location_updated_at
  // columns yet, and drivers_select_policy is not yet restricted to Accepted/In Progress bookings.
  // Live DB persistence remains disabled until the schema & RLS migration is approved and applied.
  const DRIVER_LIVE_LOCATION_SCHEMA_SUPPORTED = false;

  function isLiveDriverLocationSupported() {
    return DRIVER_LIVE_LOCATION_SCHEMA_SUPPORTED;
  }

  async function updateDriverLiveLocation({ driverId, verificationStatus, accountStatus, availabilityStatus, lat, lng }) {
    if (verificationStatus !== 'approved' || accountStatus !== 'active') {
      throw new Error('Only approved active drivers can share location.');
    }
    if (availabilityStatus !== 'online') {
      return { supported: DRIVER_LIVE_LOCATION_SCHEMA_SUPPORTED, persisted: false, reason: 'Driver is offline.' };
    }
    const latNum = Number(lat);
    const lngNum = Number(lng);
    if (!Number.isFinite(latNum) || !Number.isFinite(lngNum) || latNum < -90 || latNum > 90 || lngNum < -180 || lngNum > 180) {
      throw new Error('Invalid GPS coordinates.');
    }
    if (!DRIVER_LIVE_LOCATION_SCHEMA_SUPPORTED || !driverId) {
      return {
        supported: false,
        persisted: false,
        reason: 'Live driver location sharing is currently unavailable.',
      };
    }
    return { supported: true, persisted: true };
  }

  async function fetchDriverLiveLocationForBooking(booking) {
    if (!booking || !['Accepted', 'In Progress'].includes(booking.status) || !booking.driverId) {
      return { supported: DRIVER_LIVE_LOCATION_SCHEMA_SUPPORTED, location: null, active: false };
    }
    if (!DRIVER_LIVE_LOCATION_SCHEMA_SUPPORTED) {
      return {
        supported: false,
        location: null,
        active: true,
        reason: 'Live driver location sharing is currently unavailable.',
      };
    }
    return { supported: true, location: null, active: true };
  }

  async function toggleDriverOnline(driverId, nextOnline) {
    const client = getClient();
    const { data, error } = await client
      .from('drivers')
      .update({ availability_status: nextOnline ? 'online' : 'offline' })
      .eq('id', driverId)
      .select('id, user_id, city, vehicle_type, vehicle_number, vehicle_capacity, photo_url, availability_status, verification_status, created_at')
      .single();

    if (error) throw error;
    return data;
  }

  async function acceptBooking(bookingUuid) {
    const client = getClient();
    const { data, error } = await client.rpc('accept_booking', {
      p_booking_id: bookingUuid,
    });
    if (error) throw error;
    return getAdapter().bookings.fromRow(data);
  }

  async function rejectBooking(bookingUuid, reason = null) {
    const client = getClient();
    const { data, error } = await client.rpc('reject_booking', {
      p_booking_id: bookingUuid,
      p_reason: reason || null,
    });
    if (error) throw error;
    return getAdapter().bookingDriverRejections.fromRow(data);
  }

  async function updateDriverBookingStatus(bookingUuid, nextStatus) {
    const client = getClient();
    const { data, error } = await client
      .from('bookings')
      .update({ status: nextStatus })
      .eq('id', bookingUuid)
      .select('id, booking_code, customer_id, driver_id, service_id, service, pickup_location, drop_location, vehicle_type, car_model, estimated_distance, status, created_at, updated_at')
      .single();

    if (error) throw error;
    return getAdapter().bookings.fromRow(data);
  }

  async function updateDriverProfile(userId, driverId, details) {
    const client = getClient();
    const adapter = getAdapter();

    const { data: profileData, error: profErr } = await client
      .from('profiles')
      .update(adapter.profiles.toSelfUpdateRow(details))
      .eq('id', userId)
      .select('id, full_name, phone, email, role, account_status, created_at')
      .single();
    if (profErr) throw profErr;

    const { data: driverData, error: drvErr } = await client
      .from('drivers')
      .update({
        city: details.city,
        vehicle_type: details.vehicleType,
        vehicle_number: details.vehiclePlate,
        vehicle_capacity: details.vehicleCapacity,
      })
      .eq('id', driverId)
      .select('id, user_id, city, vehicle_type, vehicle_number, vehicle_capacity, photo_url, availability_status, verification_status, created_at')
      .single();
    if (drvErr) throw drvErr;

    return { profile: profileData, driver: driverData };
  }

  async function fetchAdminData() {
    const client = getClient();
    const adapter = getAdapter();

    const [profilesRes, driversRes, servicesRes, bookingsRes, historyRes, rejectionsRes] = await Promise.all([
      client.from('profiles').select('id, full_name, phone, email, role, account_status, created_at').order('created_at', { ascending: false }),
      client.from('drivers').select('id, user_id, city, vehicle_type, vehicle_number, vehicle_capacity, photo_url, availability_status, verification_status, created_at').order('created_at', { ascending: false }),
      client.from('services').select('id, service_name, description, eta_label, is_active, created_at').order('created_at', { ascending: true }),
      client.from('bookings').select('*').order('created_at', { ascending: false }),
      client.from('booking_status_history').select('id, booking_id, previous_status, new_status, changed_by, changed_by_role, note, changed_at').order('changed_at', { ascending: true }),
      client.from('booking_driver_rejections').select('id, booking_id, driver_id, rejection_reason, rejected_at').order('rejected_at', { ascending: false }),
    ]);

    for (const res of [profilesRes, driversRes, servicesRes, bookingsRes, historyRes, rejectionsRes]) {
      if (res.error) throw res.error;
    }

    const profileRows = profilesRes.data || [];
    const profileMap = new Map(profileRows.map((p) => [p.id, p]));

    const customers = profileRows
      .filter((p) => p.role === 'customer')
      .map((p) => adapter.profiles.fromRow(p));

    const drivers = (driversRes.data || []).map((d) => {
      const prof = profileMap.get(d.user_id) || {};
      return adapter.drivers.fromRow(d, prof);
    });
    const driverMap = new Map(drivers.map((d) => [d.id, d]));

    const services = (servicesRes.data || []).map((s) => adapter.services.fromRow(s));

    const historyByBooking = new Map();
    (historyRes.data || []).forEach((h) => {
      const item = adapter.bookingStatusHistory.fromRow(h);
      const list = historyByBooking.get(h.booking_id) || [];
      list.push(item);
      historyByBooking.set(h.booking_id, list);
    });

    const rejectionsByBooking = new Map();
    (rejectionsRes.data || []).forEach((r) => {
      const item = adapter.bookingDriverRejections.fromRow(r);
      const drv = driverMap.get(r.driver_id);
      item.driverName = drv ? drv.fullName : r.driver_id;
      const list = rejectionsByBooking.get(r.booking_id) || [];
      list.push(item);
      rejectionsByBooking.set(r.booking_id, list);
    });

    let platformSettings = null;
    let settingsAudit = [];
    let servicePricing = [];
    let quotes = [];
    let payments = [];
    let driverEarnings = [];
    let pricingSchemaReady = false;

    try {
      const [psRes, auditRes, spRes, qRes, pRes, deRes] = await Promise.all([
        client.from('platform_settings').select('*').eq('id', true).maybeSingle(),
        client.from('platform_settings_audit').select('*').order('changed_at', { ascending: false }).limit(25),
        client.from('service_pricing').select('*').order('effective_from', { ascending: false }),
        client.from('booking_price_quotes').select('*').order('created_at', { ascending: false }).limit(200),
        client.from('payments').select('*').order('created_at', { ascending: false }).limit(200),
        client.from('driver_earnings').select('*').order('created_at', { ascending: false }).limit(200),
      ]);

      if (!psRes.error && !spRes.error) {
        pricingSchemaReady = true;
        platformSettings = adapter.platformSettings.fromRow(psRes.data);
        settingsAudit = Array.isArray(auditRes.data) ? auditRes.data : [];
        servicePricing = (spRes.data || []).map((r) => adapter.servicePricing.fromRow(r));
        quotes = (qRes.data || []).map((r) => adapter.bookingPriceQuotes.fromRow(r));
        payments = (pRes.data || []).map((r) => adapter.payments.fromRow(r));
        driverEarnings = (deRes.data || []).map((r) => adapter.driverEarnings.fromRow(r));
      } else if (!isMissingRelationError(psRes.error || spRes.error)) {
        throw (psRes.error || spRes.error);
      }
    } catch (optErr) {
      if (!isMissingRelationError(optErr)) {
        throw optErr;
      }
    }

    const quoteByBooking = new Map(quotes.filter((q) => q.bookingId).map((q) => [q.bookingId, q]));
    const paymentByBooking = new Map(payments.filter((p) => p.bookingId).map((p) => [p.bookingId, p]));

    const bookings = (bookingsRes.data || []).map((b) => {
      const base = adapter.bookings.fromRow(b);
      const cust = profileMap.get(b.customer_id);
      const drv = b.driver_id ? driverMap.get(b.driver_id) : null;
      return {
        ...base,
        customerName: cust ? cust.full_name : 'Customer',
        customerPhone: cust ? (cust.phone || cust.email || '-') : '-',
        driverName: drv ? drv.fullName : null,
        driverVehicle: drv ? `${drv.vehicleType} • ${drv.vehiclePlate}` : null,
        history: historyByBooking.get(b.id) || [],
        rejections: rejectionsByBooking.get(b.id) || [],
        quote: quoteByBooking.get(b.id) || null,
        payment: paymentByBooking.get(b.id) || null,
      };
    });

    return {
      customers,
      drivers,
      services,
      bookings,
      pricingSchemaReady,
      platformSettings,
      settingsAudit,
      servicePricing,
      quotes,
      payments,
      driverEarnings,
    };
  }

  async function adminSetAccountStatus(userId, nextStatus) {
    const client = getClient();
    const { data, error } = await client
      .from('profiles')
      .update({ account_status: nextStatus })
      .eq('id', userId)
      .select('id, full_name, phone, email, role, account_status, created_at')
      .single();
    if (error) throw error;
    return data;
  }

  async function adminSetDriverVerification(driverId, nextVerificationStatus) {
    const client = getClient();
    const { data, error } = await client
      .from('drivers')
      .update({ verification_status: nextVerificationStatus })
      .eq('id', driverId)
      .select('id, user_id, city, vehicle_type, vehicle_number, vehicle_capacity, photo_url, availability_status, verification_status, created_at')
      .single();
    if (error) throw error;
    return data;
  }

  async function adminUpdateBooking(bookingUuid, { status, driver_id }) {
    const client = getClient();
    const allowedStatuses = ['Pending', 'Accepted', 'Rejected', 'In Progress', 'Completed', 'Cancelled'];
    if (!allowedStatuses.includes(status)) {
      throw new Error(`Invalid booking status "${status}".`);
    }
    const patch = { status };
    if (driver_id !== undefined) patch.driver_id = driver_id;
    const { data, error } = await client
      .from('bookings')
      .update(patch)
      .eq('id', bookingUuid)
      .select('id, booking_code, customer_id, driver_id, service_id, service, pickup_location, drop_location, vehicle_type, car_model, estimated_distance, status, created_at, updated_at')
      .single();
    if (error) throw error;
    return getAdapter().bookings.fromRow(data);
  }

  async function adminSaveService(payload, existingId = null) {
    const client = getClient();
    const row = getAdapter().services.toRow(payload);
    if (existingId) {
      const { data, error } = await client
        .from('services')
        .update(row)
        .eq('id', existingId)
        .select('id, service_name, description, eta_label, is_active, created_at')
        .single();
      if (error) throw error;
      return getAdapter().services.fromRow(data);
    }

    const { data, error } = await client
      .from('services')
      .insert(row)
      .select('id, service_name, description, eta_label, is_active, created_at')
      .single();
    if (error) throw error;
    return getAdapter().services.fromRow(data);
  }

  async function adminDeleteService(serviceId) {
    const client = getClient();
    const { error } = await client.from('services').delete().eq('id', serviceId);
    if (error) throw error;
    return true;
  }

  async function adminUpsertServicePricing(params) {
    const client = getClient();
    const { data, error } = await client.rpc('admin_upsert_service_pricing', {
      p_service_id: params.serviceId,
      p_vehicle_category: params.vehicleCategory,
      p_base_fare_paise: params.baseFarePaise,
      p_included_distance_km: params.includedDistanceKm,
      p_extra_per_km_paise: params.extraPerKmPaise,
      p_minimum_fare_paise: params.minimumFarePaise,
      p_waiting_free_minutes: params.waitingFreeMinutes ?? 15,
      p_waiting_charge_per_min_paise: params.waitingChargePerMinPaise ?? 0,
      p_permitted_additional_charges: params.permittedAdditionalCharges || [],
      p_activate: params.active !== false,
    });
    if (error) throw error;
    return getAdapter().servicePricing.fromRow(data);
  }

  async function adminSetPricingActive(pricingId, nextActive) {
    const client = getClient();
    const patch = {
      is_active: Boolean(nextActive),
      effective_until: nextActive ? null : new Date().toISOString(),
    };
    const { data, error } = await client
      .from('service_pricing')
      .update(patch)
      .eq('id', pricingId)
      .select('*')
      .single();
    if (error) throw error;
    return getAdapter().servicePricing.fromRow(data);
  }

  async function adminUpdatePlatformSettings(params) {
    const client = getClient();
    const { data, error } = await client
      .from('platform_settings')
      .update({
        commission_percent: params.commissionPercent,
        cash_enabled: Boolean(params.cashEnabled),
        razorpay_enabled: Boolean(params.razorpayEnabled),
        quote_ttl_minutes: params.quoteTtlMinutes,
        audit_note: params.auditNote || 'Admin settings update',
      })
      .eq('id', true)
      .select('*')
      .single();
    if (error) throw error;
    return getAdapter().platformSettings.fromRow(data);
  }

  async function adminMarkCashReconciled(paymentId) {
    const client = getClient();
    const { data, error } = await client.rpc('admin_mark_cash_reconciled', {
      p_payment_id: paymentId,
    });
    if (error) throw error;
    return getAdapter().payments.fromRow(data);
  }

  async function adminMarkEarningPaidOut(earningId, payoutReference) {
    const client = getClient();
    const { data, error } = await client.rpc('admin_mark_earning_paid_out', {
      p_earning_id: earningId,
      p_payout_reference: payoutReference,
    });
    if (error) throw error;
    return getAdapter().driverEarnings.fromRow(data);
  }

  async function adminInitiateRazorpayRefund({ paymentId, reason }) {
    return invokeEdgeFunction('initiate-razorpay-refund', { paymentId, reason });
  }

  window.CarTowingLiveBackend = Object.freeze({
    isLiveEnabled,
    getConfigProblem,
    getLastAuthError,
    formatSupabaseError,
    isRateLimitError,
    extractRateLimitCooldownSeconds,
    subscribeAuthChanges,
    getSessionContext,
    registerCustomer,
    resendConfirmationEmail,
    registerDriver,
    completeDriverProfile,
    signInWithRole,
    sendPasswordReset,
    signOut,
    fetchServices,
    fetchActiveServicePricing,
    fetchCustomerData,
    fetchPaymentCapabilities,
    calculateBookingQuote,
    confirmCashBooking,
    createRazorpayOrder,
    verifyRazorpayPayment,
    createBookingWithBill,
    createBooking,
    cancelBooking,
    updateCustomerProfile,
    fetchDriverData,
    toggleDriverOnline,
    isLiveDriverLocationSupported,
    updateDriverLiveLocation,
    fetchDriverLiveLocationForBooking,
    acceptBooking,
    rejectBooking,
    updateDriverBookingStatus,
    updateDriverProfile,
    fetchAdminData,
    adminSetAccountStatus,
    adminSetDriverVerification,
    adminUpdateBooking,
    adminSaveService,
    adminDeleteService,
    adminUpsertServicePricing,
    adminSetPricingActive,
    adminUpdatePlatformSettings,
    adminMarkCashReconciled,
    adminMarkEarningPaidOut,
    adminInitiateRazorpayRefund,
  });
})();
