import 'dart:convert';
import 'dart:io';

import '../core/supabase_config.dart';
import '../models/app_models.dart';
import 'native_bridge.dart';
import 'realtime_service.dart';

class _BackendException implements Exception {
  const _BackendException(
    this.message, {
    this.code,
    this.statusCode,
  });

  final String message;
  final String? code;
  final int? statusCode;

  @override
  String toString() => message;
}

class SupabaseService {
  SupabaseService._();

  static final SupabaseService instance = SupabaseService._();
  final HttpClient _http = HttpClient();

  static const String _sessionKey = 'car_towing_auth_session_v1';

  bool _initialized = false;
  String? _initError;
  String? _accessToken;
  String? _refreshToken;
  String? _currentUserId;

  bool get isReady => _initialized && _initError == null;
  String? get initError => _initError;
  String? get currentUserId => _currentUserId;

  Future<void> initialize() async {
    if (_initialized) return;
    if (!SupabaseAppConfig.isValidPublicConfig) {
      _initError = 'Backend configuration is invalid.';
      return;
    }
    _initialized = true;
    _initError = null;
    RealtimeSyncService.instance.start(accessToken: _accessToken);
  }

  Uri _buildUri(String path, [Map<String, String>? query]) {
    final base = SupabaseAppConfig.projectUrl.replaceAll(RegExp(r'/$'), '');
    return Uri.parse('$base$path').replace(queryParameters: query);
  }

  bool _isMissingRelationError(_BackendException err) {
    final code = (err.code ?? '').toUpperCase();
    final msg = err.message.toLowerCase();
    return err.statusCode == 404 ||
        code == '42P01' ||
        code == 'PGRST205' ||
        msg.contains('does not exist') ||
        msg.contains('schema cache');
  }

  Future<void> _persistSession() async {
    if (_accessToken == null || _currentUserId == null) {
      await NativeBridge.remove(_sessionKey);
      return;
    }
    await NativeBridge.setString(
      _sessionKey,
      jsonEncode({
        'access_token': _accessToken,
        'refresh_token': _refreshToken,
        'user_id': _currentUserId,
      }),
    );
  }

  Future<void> _clearSessionLocal() async {
    _accessToken = null;
    _refreshToken = null;
    _currentUserId = null;
    RealtimeSyncService.instance.updateToken(null);
    await NativeBridge.remove(_sessionKey);
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool requireAuth = false,
    Map<String, String>? extraHeaders,
    bool allowRefreshRetry = true,
  }) async {
    if (!isReady) {
      throw const _BackendException(
        'Service temporarily unavailable. Please try again later.',
      );
    }
    if (requireAuth && (_accessToken == null || _accessToken!.isEmpty)) {
      throw const _BackendException('Please sign in to continue.');
    }

    final uri = _buildUri(path, query);
    final req = await _http.openUrl(method, uri);
    req.headers.set('apikey', SupabaseAppConfig.publicAnonKey);
    req.headers.set('Accept', 'application/json');
    final token = _accessToken;
    if (token != null && token.isNotEmpty) {
      req.headers.set('Authorization', 'Bearer $token');
    } else {
      req.headers.set('Authorization', 'Bearer ${SupabaseAppConfig.publicAnonKey}');
    }
    if (extraHeaders != null) {
      extraHeaders.forEach(req.headers.set);
    }
    if (body != null) {
      req.headers.set('Content-Type', 'application/json; charset=utf-8');
      req.add(utf8.encode(jsonEncode(body)));
    }

    final res = await req.close();
    final rawText = await res.transform(utf8.decoder).join();
    dynamic parsed;
    if (rawText.trim().isNotEmpty) {
      try {
        parsed = jsonDecode(rawText);
      } catch (_) {
        parsed = null;
      }
    }

    if (res.statusCode >= 200 && res.statusCode < 300) {
      return parsed;
    }

    if (res.statusCode == 401 &&
        requireAuth &&
        allowRefreshRetry &&
        _refreshToken != null &&
        _refreshToken!.isNotEmpty) {
      final refreshed = await _tryRefreshSession();
      if (refreshed) {
        return _request(
          method,
          path,
          query: query,
          body: body,
          requireAuth: requireAuth,
          extraHeaders: extraHeaders,
          allowRefreshRetry: false,
        );
      }
    }

    final map = parsed is Map<String, dynamic> ? parsed : <String, dynamic>{};
    final msg = (map['error_description'] ??
            map['msg'] ??
            map['message'] ??
            map['error'] ??
            'Request failed (${res.statusCode}).')
        .toString();
    final code = (map['error_code'] ?? map['code'])?.toString();
    throw _BackendException(msg, code: code, statusCode: res.statusCode);
  }

  Future<bool> _tryRefreshSession() async {
    final rt = _refreshToken;
    if (rt == null || rt.isEmpty) return false;
    try {
      final res = await _request(
        'POST',
        '/auth/v1/token',
        query: {'grant_type': 'refresh_token'},
        body: {'refresh_token': rt},
        allowRefreshRetry: false,
      );
      if (res is! Map<String, dynamic>) return false;
      final newAccess = res['access_token']?.toString();
      final newRefresh = res['refresh_token']?.toString() ?? rt;
      final userMap = res['user'] is Map<String, dynamic>
          ? res['user'] as Map<String, dynamic>
          : null;
      final uid = userMap?['id']?.toString() ?? _currentUserId;
      if (newAccess == null || newAccess.isEmpty || uid == null) {
        return false;
      }
      _accessToken = newAccess;
      _refreshToken = newRefresh;
      _currentUserId = uid;
      await _persistSession();
      RealtimeSyncService.instance.updateToken(_accessToken);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> _invokeEdgeFunction(
    String functionName,
    Map<String, dynamic> payload,
  ) async {
    final res = await _request(
      'POST',
      '/functions/v1/${Uri.encodeComponent(functionName)}',
      requireAuth: true,
      body: payload,
    );
    return res is Map<String, dynamic> ? res : <String, dynamic>{};
  }

  String friendlyError(Object error, [String fallback = 'Request failed.']) {
    if (error is GpsException) {
      return error.message;
    }
    if (error is _BackendException) {
      final msg = error.message.toLowerCase();
      final code = (error.code ?? '').toLowerCase();
      if (code == 'email_not_confirmed' || msg.contains('email not confirmed')) {
        return 'Your email address is not confirmed yet. Please check your inbox for the verification link.';
      }
      if (code == 'invalid_credentials' ||
          msg.contains('invalid login credentials')) {
        return 'Invalid email or password. Please verify your credentials and try again.';
      }
      if (msg.contains('rate limit') || error.statusCode == 429) {
        return 'Too many requests. Please wait a moment and try again.';
      }
      if (code == '42501' || msg.contains('row-level security')) {
        return 'You do not have permission to perform this action.';
      }
      if (code == '23505') {
        return 'A record with this identifier already exists.';
      }
      if (code == 'pgrst202' || msg.contains('create_booking_with_bill')) {
        return 'Database migration 202612070001 has not been applied on Supabase yet. Please run supabase/migrations/202612070001_fixed_service_pricing_and_ui_payment_selection.sql in Supabase SQL Editor.';
      }
      if ((error.statusCode ?? 0) >= 500 ||
          msg.contains('supabase') ||
          msg.contains('postgres') ||
          msg.contains('service_role')) {
        return 'Service temporarily unavailable. Please try again later.';
      }
      return error.message;
    }
    if (error is SocketException || error is HandshakeException) {
      return 'Service temporarily unavailable. Please check your internet connection and try again.';
    }
    final text = error.toString().replaceFirst('Exception: ', '');
    return text.isEmpty ? fallback : text;
  }

  Future<SessionContext?> restoreSession() async {
    if (!isReady) return null;
    if (_accessToken == null || _currentUserId == null) {
      final raw = await NativeBridge.getString(_sessionKey);
      if (raw != null && raw.trim().isNotEmpty) {
        try {
          final parsed = jsonDecode(raw) as Map<String, dynamic>;
          _accessToken = parsed['access_token']?.toString();
          _refreshToken = parsed['refresh_token']?.toString();
          _currentUserId = parsed['user_id']?.toString();
        } catch (_) {
          await _clearSessionLocal();
        }
      }
    }
    if (_accessToken == null || _currentUserId == null) {
      RealtimeSyncService.instance.start(accessToken: null);
      return null;
    }

    try {
      final ctx = await _loadContextForUser(_currentUserId!);
      RealtimeSyncService.instance.start(accessToken: _accessToken);
      return ctx;
    } catch (_) {
      final refreshed = await _tryRefreshSession();
      if (!refreshed || _currentUserId == null) {
        await _clearSessionLocal();
        return null;
      }
      final ctx = await _loadContextForUser(_currentUserId!);
      RealtimeSyncService.instance.start(accessToken: _accessToken);
      return ctx;
    }
  }

  Future<SessionContext> _loadContextForUser(String userId) async {
    final rows = await _request(
      'GET',
      '/rest/v1/profiles',
      requireAuth: true,
      query: {
        'select': 'id,full_name,phone,email,role,account_status,created_at',
        'id': 'eq.$userId',
        'limit': '1',
      },
    );

    final list = rows is List ? rows : const [];
    if (list.isEmpty) {
      await signOut();
      throw const _BackendException('Account profile could not be loaded.');
    }

    final profile = UserProfile.fromJson(Map<String, dynamic>.from(list.first));
    if (!profile.isActive) {
      await signOut();
      throw const _BackendException(
        'This account has been suspended by an administrator.',
      );
    }

    DriverProfile? driver;
    if (profile.role == 'driver') {
      final drvRows = await _request(
        'GET',
        '/rest/v1/drivers',
        requireAuth: true,
        query: {
          'select':
              'id,user_id,city,vehicle_type,vehicle_number,vehicle_capacity,availability_status,verification_status,created_at',
          'user_id': 'eq.$userId',
          'limit': '1',
        },
      );
      if (drvRows is List && drvRows.isNotEmpty) {
        driver = DriverProfile.fromJson(
          Map<String, dynamic>.from(drvRows.first),
          profile,
        );
      }
    }

    return SessionContext(profile: profile, driver: driver);
  }

  Future<SessionContext> signInWithRole({
    required String email,
    required String password,
    required String expectedRole,
  }) async {
    final res = await _request(
      'POST',
      '/auth/v1/token',
      query: {'grant_type': 'password'},
      body: {'email': email.trim(), 'password': password},
    );

    final data = res is Map<String, dynamic> ? res : <String, dynamic>{};
    final token = data['access_token']?.toString();
    final refresh = data['refresh_token']?.toString();
    final userMap = data['user'] is Map<String, dynamic>
        ? data['user'] as Map<String, dynamic>
        : null;
    final userId = userMap?['id']?.toString();
    if (token == null || userId == null) {
      throw const _BackendException('Sign in failed. Please try again.');
    }

    _accessToken = token;
    _refreshToken = refresh;
    _currentUserId = userId;
    await _persistSession();

    final ctx = await _loadContextForUser(userId);
    if (ctx.profile.role != expectedRole) {
      await signOut();
      throw _BackendException(
        'This account belongs to the "${ctx.profile.role}" role. Switch to the ${ctx.profile.role} tab.',
      );
    }
    RealtimeSyncService.instance.start(accessToken: _accessToken);
    return ctx;
  }

  Future<({bool needsEmailConfirmation, SessionContext? context})> signUpUser({
    required String fullName,
    required String phone,
    required String email,
    required String password,
    required String role,
    String? city,
    String? vehicleType,
    String? vehiclePlate,
    String? vehicleCapacity,
    bool kycConsentAccepted = false,
  }) async {
    final safeRole = role == 'driver' ? 'driver' : 'customer';
    final res = await _request(
      'POST',
      '/auth/v1/signup',
      body: {
        'email': email.trim(),
        'password': password,
        'data': {
          'full_name': fullName.trim(),
          'phone': phone.trim(),
          'role': safeRole,
          if (safeRole == 'driver') 'kyc_consent_accepted': kycConsentAccepted,
        },
      },
    );

    final data = res is Map<String, dynamic> ? res : <String, dynamic>{};
    final session = data['session'] is Map<String, dynamic>
        ? data['session'] as Map<String, dynamic>
        : null;
    final token = (session?['access_token'] ?? data['access_token'])?.toString();
    final refresh =
        (session?['refresh_token'] ?? data['refresh_token'])?.toString();
    final userObj = (data['user'] ?? session?['user']) is Map<String, dynamic>
        ? (data['user'] ?? session?['user']) as Map<String, dynamic>
        : null;
    final userId = userObj?['id']?.toString();

    if (token == null || token.isEmpty || userId == null) {
      return (needsEmailConfirmation: true, context: null);
    }

    _accessToken = token;
    _refreshToken = refresh;
    _currentUserId = userId;
    await _persistSession();

    if (safeRole == 'driver' &&
        city != null &&
        vehicleType != null &&
        vehiclePlate != null &&
        vehicleCapacity != null) {
      await registerDriverVehicle(
        userId: userId,
        city: city,
        vehicleType: vehicleType,
        vehiclePlate: vehiclePlate,
        vehicleCapacity: vehicleCapacity,
      );
      if (kycConsentAccepted) {
        try {
          await _invokeEdgeFunction('driver-identity-kyc', {
            'action': 'record_consent',
            'consentAccepted': true,
          });
        } catch (_) {}
      }
    }

    final ctx = await _loadContextForUser(userId);
    RealtimeSyncService.instance.start(accessToken: _accessToken);
    return (needsEmailConfirmation: false, context: ctx);
  }

  Future<DriverProfile> registerDriverVehicle({
    required String userId,
    required String city,
    required String vehicleType,
    required String vehiclePlate,
    required String vehicleCapacity,
  }) async {
    final res = await _request(
      'POST',
      '/rest/v1/drivers',
      requireAuth: true,
      extraHeaders: {'Prefer': 'return=representation'},
      body: {
        'user_id': userId,
        'city': city.trim(),
        'vehicle_type': vehicleType,
        'vehicle_number': vehiclePlate.trim().toUpperCase(),
        'vehicle_capacity': vehicleCapacity,
        'availability_status': 'offline',
        'verification_status': 'pending',
      },
    );
    final list = res is List ? res : [res];
    return DriverProfile.fromJson(Map<String, dynamic>.from(list.first));
  }

  Future<void> signOut() async {
    try {
      if (_accessToken != null && _accessToken!.isNotEmpty) {
        await _request(
          'POST',
          '/auth/v1/logout',
          requireAuth: true,
          allowRefreshRetry: false,
        );
      }
    } catch (_) {
      // Clear local session regardless of network outcome
    } finally {
      await _clearSessionLocal();
    }
  }

  // --------------------------------------------------------------------------
  // REMOTE CONFIG, SERVICES & PRICING (LIVE UPDATES WITHOUT REINSTALL)
  // --------------------------------------------------------------------------

  Future<List<TowingServiceItem>> fetchServices() async {
    if (!isReady) return const [];
    final rows = await _request(
      'GET',
      '/rest/v1/services',
      query: {
        'select': 'id,service_name,description,eta_label,is_active',
        'order': 'created_at.asc',
      },
    );
    return (rows is List ? rows : const [])
        .map((r) => TowingServiceItem.fromJson(Map<String, dynamic>.from(r)))
        .toList();
  }

  Future<PlatformSettingsConfig> fetchPlatformSettings() async {
    if (!isReady || _accessToken == null) {
      return PlatformSettingsConfig.defaults();
    }
    try {
      final rows = await _request(
        'GET',
        '/rest/v1/platform_settings',
        requireAuth: true,
        query: {
          'select': '*',
          'id': 'eq.true',
          'limit': '1',
        },
      );
      if (rows is List && rows.isNotEmpty) {
        return PlatformSettingsConfig.fromJson(
          Map<String, dynamic>.from(rows.first),
        );
      }
    } on _BackendException catch (err) {
      if (!_isMissingRelationError(err)) rethrow;
    } catch (_) {
      // Use defaults if optional migration table is absent
    }
    return PlatformSettingsConfig.defaults();
  }

  Future<List<ServicePricingItem>> fetchActiveServicePricing() async {
    if (!isReady || _accessToken == null) return const [];
    try {
      final rows = await _request(
        'GET',
        '/rest/v1/service_pricing',
        requireAuth: true,
        query: {
          'select':
              'id,service_id,vehicle_category,base_fare_paise,included_distance_km,extra_per_km_paise,minimum_fare_paise,waiting_free_minutes,waiting_charge_per_min_paise,permitted_additional_charges,is_active,version_number',
          'is_active': 'eq.true',
          'order': 'effective_from.desc',
        },
      );
      return (rows is List ? rows : const [])
          .map((r) => ServicePricingItem.fromJson(Map<String, dynamic>.from(r)))
          .toList();
    } on _BackendException catch (err) {
      if (_isMissingRelationError(err)) return const [];
      rethrow;
    }
  }

  Future<PaymentCapabilities> fetchPaymentCapabilities() async {
    try {
      final res = await _invokeEdgeFunction('calculate-quote', {
        'action': 'capabilities',
      });
      final caps = res['capabilities'] is Map<String, dynamic>
          ? res['capabilities'] as Map<String, dynamic>
          : const <String, dynamic>{};
      final settingsMap = res['settings'] is Map<String, dynamic>
          ? res['settings'] as Map<String, dynamic>
          : const <String, dynamic>{};
      final methodsRaw = caps['supportedOnlineMethods'] is List
          ? (caps['supportedOnlineMethods'] as List)
              .map((e) => e.toString())
              .toList()
          : const ['UPI', 'Cards', 'Net Banking', 'Wallets'];
      return PaymentCapabilities(
        cashAvailable: caps['cashAvailable'] != false,
        onlineAvailable: caps['onlineAvailable'] == true,
        routeAvailable: caps['routeAvailable'] == true,
        supportedOnlineMethods: methodsRaw,
        onlineUnavailableReason: (caps['onlineUnavailableReason'] ??
                'Online Razorpay checkout requires Test Mode secrets and Admin enablement.')
            .toString(),
        pricingEdgeAvailable: true,
        commissionPercent:
            (settingsMap['commissionPercent'] as num?)?.round() ?? 25,
      );
    } catch (_) {
      final settings = await fetchPlatformSettings();
      return PaymentCapabilities(
        cashAvailable: settings.cashEnabled,
        onlineAvailable: false,
        routeAvailable: false,
        supportedOnlineMethods: const ['UPI', 'Cards', 'Net Banking'],
        onlineUnavailableReason:
            'Pricing & Razorpay Edge Functions are temporarily unavailable. Cash booking fallback applies if enabled.',
        pricingEdgeAvailable: false,
        commissionPercent: settings.commissionPercent,
      );
    }
  }

  Future<BookingPriceQuote> calculateBookingQuote({
    required String? serviceId,
    required String serviceName,
    required String vehicleCategory,
    required String vehicleTypeLabel,
    required String carModel,
    required String pickupAddress,
    required String dropAddress,
    required double pickupLat,
    required double pickupLng,
    required double dropLat,
    required double dropLng,
    String paymentMethod = 'cash',
    List<String> selectedAddonCodes = const [],
  }) async {
    final res = await _invokeEdgeFunction('calculate-quote', {
      'serviceId': serviceId ?? '',
      'serviceName': serviceName,
      'vehicleCategory': vehicleCategory,
      'vehicleTypeLabel': vehicleTypeLabel,
      'carModel': carModel.trim(),
      'pickupAddress': pickupAddress.trim(),
      'dropAddress': dropAddress.trim(),
      'pickupCoords': {'lat': pickupLat, 'lng': pickupLng},
      'dropCoords': {'lat': dropLat, 'lng': dropLng},
      'paymentMethod': paymentMethod == 'razorpay' ? 'razorpay' : 'cash',
      'selectedAddonCodes': selectedAddonCodes,
    });
    final qMap = res['quote'] is Map<String, dynamic>
        ? res['quote'] as Map<String, dynamic>
        : throw const _BackendException('Quote details missing in response.');
    return BookingPriceQuote.fromJson(qMap);
  }

  Future<BookingRecord> confirmCashBooking(String quoteId) async {
    final res = await _invokeEdgeFunction('confirm-cash-booking', {
      'quoteId': quoteId,
      'acceptedQuote': true,
    });
    final bMap = res['booking'] is Map<String, dynamic>
        ? res['booking'] as Map<String, dynamic>
        : throw const _BackendException('Booking confirmation failed.');
    return BookingRecord.fromJson(bMap);
  }

  Future<({String keyId, String orderId, int amountPaise, String paymentId})>
      createRazorpayOrder(String quoteId) async {
    final res = await _invokeEdgeFunction('create-razorpay-order', {
      'quoteId': quoteId,
      'acceptedQuote': true,
    });
    final keyId = (res['keyId'] ?? '').toString();
    final orderId = (res['orderId'] ?? '').toString();
    final paymentId = (res['paymentId'] ?? '').toString();
    final amountPaise = (res['amountPaise'] as num?)?.round() ?? 0;
    if (!keyId.startsWith('rzp_test_') || orderId.isEmpty || amountPaise <= 0) {
      throw const _BackendException(
        'Invalid Razorpay Test Mode order response from server.',
      );
    }
    return (
      keyId: keyId,
      orderId: orderId,
      amountPaise: amountPaise,
      paymentId: paymentId,
    );
  }

  Future<BookingRecord> verifyRazorpayPayment({
    required String quoteId,
    required String orderId,
    required String paymentId,
    required String signature,
  }) async {
    final res = await _invokeEdgeFunction('verify-razorpay-payment', {
      'quoteId': quoteId,
      'razorpay_order_id': orderId,
      'razorpay_payment_id': paymentId,
      'razorpay_signature': signature,
    });
    final bMap = res['booking'] is Map<String, dynamic>
        ? res['booking'] as Map<String, dynamic>
        : throw const _BackendException('Payment verified but booking failed.');
    return BookingRecord.fromJson(bMap);
  }

  // --------------------------------------------------------------------------
  // CUSTOMER OPERATIONS
  // --------------------------------------------------------------------------

  Future<List<BookingRecord>> fetchCustomerBookings(String customerId) async {
    final rows = await _request(
      'GET',
      '/rest/v1/bookings',
      requireAuth: true,
      query: {
        'select': '*',
        'customer_id': 'eq.$customerId',
        'order': 'created_at.desc',
      },
    );
    final bookingRows = (rows is List ? rows : const [])
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
    if (bookingRows.isEmpty) return const [];

    final driverIds = bookingRows
        .map((b) => b['driver_id']?.toString())
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    final bookingIds = bookingRows.map((b) => b['id'].toString()).toList();

    final driverMap = <String, Map<String, dynamic>>{};
    if (driverIds.isNotEmpty) {
      try {
        final drvRows = await _request(
          'GET',
          '/rest/v1/drivers',
          requireAuth: true,
          query: {
            'select':
                'id,city,vehicle_type,vehicle_number,vehicle_capacity,verification_status',
            'id': 'in.(${driverIds.join(',')})',
          },
        );
        if (drvRows is List) {
          for (final d in drvRows) {
            final map = Map<String, dynamic>.from(d);
            driverMap[map['id'].toString()] = map;
          }
        }
      } catch (_) {}
    }

    final quotesMap = <String, BookingPriceQuote>{};
    final paymentsMap = <String, PaymentRecord>{};
    final historyMap = <String, List<BookingStatusEvent>>{};

    if (bookingIds.isNotEmpty) {
      final inFilter = 'in.(${bookingIds.join(',')})';
      try {
        final histRows = await _request(
          'GET',
          '/rest/v1/booking_status_history',
          requireAuth: true,
          query: {
            'select':
                'booking_id,previous_status,new_status,changed_by_role,note,changed_at',
            'booking_id': inFilter,
            'order': 'changed_at.asc',
          },
        );
        if (histRows is List) {
          for (final h in histRows) {
            final m = Map<String, dynamic>.from(h);
            final bid = (m['booking_id'] ?? '').toString();
            historyMap.putIfAbsent(bid, () => []);
            historyMap[bid]!.add(BookingStatusEvent.fromJson(m));
          }
        }
      } catch (_) {}

      try {
        final qRows = await _request(
          'GET',
          '/rest/v1/booking_price_quotes',
          requireAuth: true,
          query: {
            'select': '*',
            'booking_id': inFilter,
          },
        );
        if (qRows is List) {
          for (final q in qRows) {
            final parsed =
                BookingPriceQuote.fromJson(Map<String, dynamic>.from(q));
            if (parsed.bookingId != null) {
              quotesMap[parsed.bookingId!] = parsed;
            }
          }
        }
      } catch (_) {}

      try {
        final pRows = await _request(
          'GET',
          '/rest/v1/payments',
          requireAuth: true,
          query: {
            'select': '*',
            'booking_id': inFilter,
          },
        );
        if (pRows is List) {
          for (final p in pRows) {
            final parsed = PaymentRecord.fromJson(Map<String, dynamic>.from(p));
            if (parsed.bookingId != null) {
              paymentsMap[parsed.bookingId!] = parsed;
            }
          }
        }
      } catch (_) {}
    }

    return bookingRows.map((row) {
      final bid = row['id'].toString();
      final did = row['driver_id']?.toString();
      final drv = did != null ? driverMap[did] : null;
      return BookingRecord.fromJson(
        row,
        driverName: drv != null ? 'Verified Partner (${drv['city']})' : null,
        driverVehicle: drv != null
            ? '${drv['vehicle_type']} • ${drv['vehicle_number']}'
            : null,
        quote: quotesMap[bid],
        payment: paymentsMap[bid],
        history: historyMap[bid] ?? const [],
      );
    }).toList();
  }

  Future<BookingRecord> createBookingWithBill({
    required String serviceId,
    required String serviceName,
    required String vehicleType,
    required String carModel,
    required String pickupLocation,
    required String dropLocation,
    String? estimatedDistance,
    required String paymentMethod, // 'CASH' | 'ONLINE'
  }) async {
    final res = await _request(
      'POST',
      '/rest/v1/rpc/create_booking_with_bill',
      requireAuth: true,
      body: {
        'p_service_id': serviceId,
        'p_vehicle_type': vehicleType,
        'p_car_model': carModel.trim(),
        'p_pickup_location': pickupLocation.trim(),
        'p_drop_location': dropLocation.trim(),
        'p_estimated_distance':
            (estimatedDistance != null && estimatedDistance.trim().isNotEmpty)
                ? estimatedDistance.trim()
                : null,
        'p_payment_method': paymentMethod.trim().toUpperCase(),
      },
    );
    final rawMap = res is List
        ? Map<String, dynamic>.from(res.first)
        : Map<String, dynamic>.from(res as Map);
    final created = BookingRecord.fromJson(rawMap);
    try {
      await _invokeEdgeFunction('dispatch-booking-notifications', {
        'bookingId': created.id,
        'eventType': 'new_booking',
      });
    } catch (_) {
      // Best-effort notification dispatch
    }
    return created;
  }

  Future<BookingRecord> createBooking({
    required String customerId,
    required String? serviceId,
    required String service,
    required String pickupLocation,
    required String dropLocation,
    required String vehicleType,
    required String carModel,
    String? estimatedDistance,
  }) async {
    final res = await _request(
      'POST',
      '/rest/v1/bookings',
      requireAuth: true,
      extraHeaders: {'Prefer': 'return=representation'},
      body: {
        'customer_id': customerId,
        'service_id': serviceId,
        'service': service,
        'pickup_location': pickupLocation.trim(),
        'drop_location': dropLocation.trim(),
        'vehicle_type': vehicleType,
        'car_model': carModel.trim(),
        if (estimatedDistance != null && estimatedDistance.isNotEmpty)
          'estimated_distance': estimatedDistance,
        'status': 'Pending',
      },
    );
    final list = res is List ? res : [res];
    return BookingRecord.fromJson(Map<String, dynamic>.from(list.first));
  }

  Future<void> cancelPendingBooking(String bookingId) async {
    await _request(
      'PATCH',
      '/rest/v1/bookings',
      requireAuth: true,
      query: {'id': 'eq.$bookingId'},
      body: {'status': 'Cancelled'},
    );
  }

  // --------------------------------------------------------------------------
  // DRIVER OPERATIONS
  // --------------------------------------------------------------------------

  Future<
      ({
        List<BookingRecord> bookings,
        Set<String> rejectedBookingIds,
        List<DriverEarningRecord> earnings,
        List<PaymentRecord> payments,
        List<RazorpayTransferRecord> transfers,
        List<DriverDailySettlement> settlements,
        DriverPayoutAccount? payoutAccount,
        DriverKycVerification? kycVerification,
      })> fetchDriverData(String driverId) async {
    final results = await Future.wait([
      _request(
        'GET',
        '/rest/v1/bookings',
        requireAuth: true,
        query: {
          'select': '*',
          'order': 'created_at.desc',
        },
      ),
      _request(
        'GET',
        '/rest/v1/booking_driver_rejections',
        requireAuth: true,
        query: {'select': 'booking_id', 'driver_id': 'eq.$driverId'},
      ),
    ]);

    final bookingList = results[0] is List ? results[0] as List : const [];
    final rejList = results[1] is List ? results[1] as List : const [];

    List<DriverEarningRecord> earnings = const [];
    List<PaymentRecord> payments = const [];
    List<RazorpayTransferRecord> transfers = const [];
    List<DriverDailySettlement> settlements = const [];
    DriverPayoutAccount? payoutAccount;
    DriverKycVerification? kycVerification;
    final quoteByBooking = <String, BookingPriceQuote>{};
    final payByBooking = <String, PaymentRecord>{};

    try {
      final earnRaw = await _request(
        'GET',
        '/rest/v1/driver_earnings',
        requireAuth: true,
        query: {
          'select': '*',
          'driver_id': 'eq.$driverId',
          'order': 'created_at.desc',
        },
      );
      if (earnRaw is List) {
        earnings = earnRaw
            .map((r) => DriverEarningRecord.fromJson(Map<String, dynamic>.from(r)))
            .toList();
      }
    } catch (_) {}

    try {
      final payRaw = await _request(
        'GET',
        '/rest/v1/payments',
        requireAuth: true,
        query: {
          'select': '*',
          'driver_id': 'eq.$driverId',
          'order': 'created_at.desc',
        },
      );
      if (payRaw is List) {
        payments = payRaw
            .map((r) => PaymentRecord.fromJson(Map<String, dynamic>.from(r)))
            .toList();
        for (final p in payments) {
          if (p.bookingId != null) payByBooking[p.bookingId!] = p;
        }
      }
    } catch (_) {}

    try {
      final trfRaw = await _request(
        'GET',
        '/rest/v1/razorpay_transfers',
        requireAuth: true,
        query: {
          'select': '*',
          'driver_id': 'eq.$driverId',
          'order': 'created_at.desc',
        },
      );
      if (trfRaw is List) {
        transfers = trfRaw
            .map((r) => RazorpayTransferRecord.fromJson(Map<String, dynamic>.from(r)))
            .toList();
      }
    } catch (_) {}

    try {
      final setRaw = await _request(
        'GET',
        '/rest/v1/driver_daily_settlements',
        requireAuth: true,
        query: {
          'select': '*',
          'driver_id': 'eq.$driverId',
          'order': 'settlement_date.desc',
        },
      );
      if (setRaw is List) {
        settlements = setRaw
            .map((r) => DriverDailySettlement.fromJson(Map<String, dynamic>.from(r)))
            .toList();
      }
    } catch (_) {}

    try {
      final accRaw = await _request(
        'GET',
        '/rest/v1/driver_payout_accounts',
        requireAuth: true,
        query: {'select': '*', 'driver_id': 'eq.$driverId', 'limit': '1'},
      );
      if (accRaw is List && accRaw.isNotEmpty) {
        payoutAccount =
            DriverPayoutAccount.fromJson(Map<String, dynamic>.from(accRaw.first));
      }
    } catch (_) {}

    try {
      final kycRaw = await _request(
        'GET',
        '/rest/v1/driver_kyc_verifications',
        requireAuth: true,
        query: {'select': '*', 'driver_id': 'eq.$driverId', 'limit': '1'},
      );
      if (kycRaw is List && kycRaw.isNotEmpty) {
        kycVerification = DriverKycVerification.fromJson(
          Map<String, dynamic>.from(kycRaw.first),
        );
      }
    } catch (_) {}

    final visibleBookingIds = bookingList
        .map((r) => Map<String, dynamic>.from(r))
        .where((r) =>
            r['driver_id']?.toString() == driverId ||
            (r['status']?.toString() == 'Pending' && r['driver_id'] == null))
        .map((r) => r['id'].toString())
        .toList();
    if (visibleBookingIds.isNotEmpty) {
      try {
        final qRaw = await _request(
          'GET',
          '/rest/v1/booking_price_quotes',
          requireAuth: true,
          query: {'select': '*', 'booking_id': 'in.(${visibleBookingIds.join(',')})'},
        );
        if (qRaw is List) {
          for (final q in qRaw) {
            final parsed =
                BookingPriceQuote.fromJson(Map<String, dynamic>.from(q));
            if (parsed.bookingId != null) {
              quoteByBooking[parsed.bookingId!] = parsed;
            }
          }
        }
      } catch (_) {}
    }

    final bookings = bookingList.map((r) {
      final m = Map<String, dynamic>.from(r);
      final bid = m['id'].toString();
      return BookingRecord.fromJson(
        m,
        quote: quoteByBooking[bid],
        payment: payByBooking[bid],
      );
    }).toList();

    final rejectedIds = rejList
        .map((r) => (r['booking_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();

    return (
      bookings: bookings,
      rejectedBookingIds: rejectedIds,
      earnings: earnings,
      payments: payments,
      transfers: transfers,
      settlements: settlements,
      payoutAccount: payoutAccount,
      kycVerification: kycVerification,
    );
  }

  Future<({DriverKycVerification? kycVerification, String? hostedUrl, String? reason})>
      startDriverIdentityKyc({
    required bool consentAccepted,
    String action = 'start_kyc',
  }) async {
    final res = await _invokeEdgeFunction('driver-identity-kyc', {
      'action': action,
      'consentAccepted': consentAccepted,
    });
    final kycMap = res['kycVerification'] is Map<String, dynamic>
        ? res['kycVerification'] as Map<String, dynamic>
        : null;
    final cap = res['kycCapability'] is Map<String, dynamic>
        ? res['kycCapability'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return (
      kycVerification:
          kycMap != null ? DriverKycVerification.fromJson(kycMap) : null,
      hostedUrl: res['hostedKycUrl']?.toString(),
      reason: cap['reason']?.toString(),
    );
  }

  Future<DriverKycVerification?> syncDriverIdentityKyc([String? driverId]) async {
    final res = await _invokeEdgeFunction('driver-identity-kyc', {
      'action': 'sync_kyc',
      if (driverId != null) 'driverId': driverId,
    });
    final kycMap = res['kycVerification'] is Map<String, dynamic>
        ? res['kycVerification'] as Map<String, dynamic>
        : null;
    return kycMap != null ? DriverKycVerification.fromJson(kycMap) : null;
  }

  Future<({Map<String, dynamic> routeCapability, DriverPayoutAccount? account})>
      onboardDriverLinkedAccount({
    String? driverId,
    required String accountHolderName,
    required String bankName,
    required String accountNumber,
    String? confirmAccountNumber,
    required String ifscCode,
    required String email,
    required String phone,
    required bool consentAccepted,
  }) async {
    final res = await _invokeEdgeFunction('onboard-driver-linked-account', {
      'action': 'onboard_bank',
      if (driverId != null) 'driverId': driverId,
      'accountHolderName': accountHolderName.trim(),
      'bankName': bankName.trim(),
      'accountNumber': accountNumber.trim(),
      'confirmAccountNumber': (confirmAccountNumber ?? accountNumber).trim(),
      'ifscCode': ifscCode.trim().toUpperCase(),
      'email': email.trim(),
      'phone': phone.trim(),
      'consentAccepted': consentAccepted,
    });
    final cap = res['routeCapability'] is Map<String, dynamic>
        ? res['routeCapability'] as Map<String, dynamic>
        : <String, dynamic>{};
    final accMap = res['payoutAccount'] is Map<String, dynamic>
        ? res['payoutAccount'] as Map<String, dynamic>
        : null;
    return (
      routeCapability: cap,
      account: accMap != null ? DriverPayoutAccount.fromJson(accMap) : null,
    );
  }

  Future<({DriverPayoutAccount? account, bool upiSupportedForRoute, String? message})>
      onboardDriverUpiAccount({
    String? driverId,
    required String upiId,
  }) async {
    final res = await _invokeEdgeFunction('onboard-driver-linked-account', {
      'action': 'onboard_upi',
      if (driverId != null) 'driverId': driverId,
      'upiId': upiId.trim(),
    });
    final accMap = res['payoutAccount'] is Map<String, dynamic>
        ? res['payoutAccount'] as Map<String, dynamic>
        : null;
    return (
      account: accMap != null ? DriverPayoutAccount.fromJson(accMap) : null,
      upiSupportedForRoute: res['upiSupportedForRoute'] == true,
      message: res['message']?.toString(),
    );
  }

  Future<DriverPayoutAccount?> setDriverPreferredPayoutMethod({
    String? driverId,
    required String preferredMethod,
  }) async {
    final res = await _invokeEdgeFunction('onboard-driver-linked-account', {
      'action': 'set_preferred_method',
      if (driverId != null) 'driverId': driverId,
      'preferredMethod': preferredMethod,
    });
    final accMap = res['payoutAccount'] is Map<String, dynamic>
        ? res['payoutAccount'] as Map<String, dynamic>
        : null;
    return accMap != null ? DriverPayoutAccount.fromJson(accMap) : null;
  }

  Future<DriverPayoutAccount?> syncDriverLinkedAccount(String driverId) async {
    final res = await _invokeEdgeFunction('onboard-driver-linked-account', {
      'action': 'sync',
      'driverId': driverId,
    });
    final accMap = res['payoutAccount'] is Map<String, dynamic>
        ? res['payoutAccount'] as Map<String, dynamic>
        : null;
    return accMap != null ? DriverPayoutAccount.fromJson(accMap) : null;
  }

  Future<DriverProfile> toggleDriverOnline(String driverId, bool online) async {
    final res = await _request(
      'PATCH',
      '/rest/v1/drivers',
      requireAuth: true,
      extraHeaders: {'Prefer': 'return=representation'},
      query: {'id': 'eq.$driverId'},
      body: {'availability_status': online ? 'online' : 'offline'},
    );
    final list = res is List ? res : [res];
    return DriverProfile.fromJson(Map<String, dynamic>.from(list.first));
  }

  Future<void> acceptBooking(String bookingId) async {
    try {
      await _invokeEdgeFunction('driver-booking-action', {
        'action': 'accept',
        'bookingId': bookingId,
      });
    } catch (err) {
      final msg = friendlyError(err);
      if (msg.contains('(404)') || msg.toLowerCase().contains('not found')) {
        await _request(
          'POST',
          '/rest/v1/rpc/accept_booking',
          requireAuth: true,
          body: {'p_booking_id': bookingId},
        );
      } else {
        rethrow;
      }
    }
  }

  Future<void> rejectBooking(String bookingId, [String? reason]) async {
    try {
      await _invokeEdgeFunction('driver-booking-action', {
        'action': 'reject',
        'bookingId': bookingId,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      });
    } catch (err) {
      final msg = friendlyError(err);
      if (msg.contains('(404)') || msg.toLowerCase().contains('not found')) {
        await _request(
          'POST',
          '/rest/v1/rpc/reject_booking',
          requireAuth: true,
          body: {'p_booking_id': bookingId, 'p_reason': reason},
        );
      } else {
        rethrow;
      }
    }
  }

  Future<void> registerPushToken({
    required String userId,
    String? driverId,
    required String role,
    required String fcmToken,
  }) async {
    await _request(
      'POST',
      '/rest/v1/user_push_tokens',
      requireAuth: true,
      query: {'on_conflict': 'fcm_token'},
      extraHeaders: {'Prefer': 'resolution=merge-duplicates,return=minimal'},
      body: {
        'user_id': userId,
        if (driverId != null && driverId.isNotEmpty) 'driver_id': driverId,
        'role': role,
        'platform': 'android',
        'fcm_token': fcmToken,
        'is_active': true,
        'last_seen_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
    );
  }

  Future<void> deactivatePushToken(String fcmToken) async {
    await _request(
      'PATCH',
      '/rest/v1/user_push_tokens',
      requireAuth: true,
      query: {'fcm_token': 'eq.$fcmToken'},
      body: {
        'is_active': false,
        'updated_at': DateTime.now().toIso8601String(),
      },
    );
  }

  Future<void> updateMyDriverLocation(double lat, double lng) async {
    await _request(
      'POST',
      '/rest/v1/rpc/update_my_driver_location',
      requireAuth: true,
      body: {'p_lat': lat, 'p_lng': lng},
    );
  }

  Future<BookingRecord?> fetchBookingById(String bookingId) async {
    final res = await _request(
      'GET',
      '/rest/v1/bookings',
      requireAuth: true,
      query: {
        'select': '*',
        'id': 'eq.$bookingId',
        'limit': '1',
      },
    );
    if (res is List && res.isNotEmpty) {
      return BookingRecord.fromJson(Map<String, dynamic>.from(res.first));
    }
    return null;
  }

  Future<void> updateDriverBookingStatus(
    String bookingId,
    String nextStatus,
  ) async {
    await _request(
      'PATCH',
      '/rest/v1/bookings',
      requireAuth: true,
      query: {'id': 'eq.$bookingId'},
      body: {'status': nextStatus},
    );
  }

  Future<UserProfile> updateSelfProfile({
    required String userId,
    required String fullName,
    required String phone,
  }) async {
    final res = await _request(
      'PATCH',
      '/rest/v1/profiles',
      requireAuth: true,
      extraHeaders: {'Prefer': 'return=representation'},
      query: {'id': 'eq.$userId'},
      body: {
        'full_name': fullName.trim(),
        'phone': phone.trim().isEmpty ? null : phone.trim(),
      },
    );
    final list = res is List ? res : [res];
    return UserProfile.fromJson(Map<String, dynamic>.from(list.first));
  }

  // --------------------------------------------------------------------------
  // ADMIN OPERATIONS & LIVE REMOTE CONFIGURATION
  // --------------------------------------------------------------------------

  Future<
      ({
        List<UserProfile> customers,
        List<DriverProfile> drivers,
        List<TowingServiceItem> services,
        List<BookingRecord> bookings,
        PlatformSettingsConfig platformSettings,
        List<ServicePricingItem> servicePricing,
        List<DriverEarningRecord> driverEarnings,
        List<PaymentRecord> payments,
        List<DriverPayoutAccount> payoutAccounts,
        List<DriverKycVerification> driverKycs,
        List<RazorpayTransferRecord> transfers,
        List<DriverDailySettlement> dailySettlements,
        List<PlatformSettlementRecord> platformSettlements,
        bool pricingSchemaReady,
        bool routeSchemaReady,
      })> fetchAdminData() async {
    final results = await Future.wait([
      _request(
        'GET',
        '/rest/v1/profiles',
        requireAuth: true,
        query: {
          'select': 'id,full_name,phone,email,role,account_status,created_at',
          'order': 'created_at.desc',
        },
      ),
      _request(
        'GET',
        '/rest/v1/drivers',
        requireAuth: true,
        query: {
          'select':
              'id,user_id,city,vehicle_type,vehicle_number,vehicle_capacity,availability_status,verification_status,created_at',
          'order': 'created_at.desc',
        },
      ),
      _request(
        'GET',
        '/rest/v1/services',
        requireAuth: true,
        query: {
          'select': 'id,service_name,description,eta_label,is_active,created_at',
          'order': 'created_at.asc',
        },
      ),
      _request(
        'GET',
        '/rest/v1/bookings',
        requireAuth: true,
        query: {
          'select': '*',
          'order': 'created_at.desc',
        },
      ),
    ]);

    final profilesRaw = results[0] is List ? results[0] as List : const [];
    final driversRaw = results[1] is List ? results[1] as List : const [];
    final servicesRaw = results[2] is List ? results[2] as List : const [];
    final bookingsRaw = results[3] is List ? results[3] as List : const [];

    PlatformSettingsConfig platformSettings = PlatformSettingsConfig.defaults();
    List<ServicePricingItem> servicePricing = const [];
    List<DriverEarningRecord> driverEarnings = const [];
    List<PaymentRecord> payments = const [];
    List<DriverPayoutAccount> payoutAccounts = const [];
    List<DriverKycVerification> driverKycs = const [];
    List<RazorpayTransferRecord> transfers = const [];
    List<DriverDailySettlement> dailySettlements = const [];
    List<PlatformSettlementRecord> platformSettlements = const [];
    var pricingSchemaReady = false;
    var routeSchemaReady = false;

    try {
      final psRows = await _request(
        'GET',
        '/rest/v1/platform_settings',
        requireAuth: true,
        query: {'select': '*', 'id': 'eq.true', 'limit': '1'},
      );
      final spRows = await _request(
        'GET',
        '/rest/v1/service_pricing',
        requireAuth: true,
        query: {'select': '*', 'order': 'effective_from.desc'},
      );
      pricingSchemaReady = true;
      if (psRows is List && psRows.isNotEmpty) {
        platformSettings = PlatformSettingsConfig.fromJson(
          Map<String, dynamic>.from(psRows.first),
        );
      }
      if (spRows is List) {
        servicePricing = spRows
            .map((r) => ServicePricingItem.fromJson(Map<String, dynamic>.from(r)))
            .toList();
      }
      final deRows = await _request(
        'GET',
        '/rest/v1/driver_earnings',
        requireAuth: true,
        query: {'select': '*', 'order': 'created_at.desc', 'limit': '150'},
      );
      if (deRows is List) {
        driverEarnings = deRows
            .map((r) => DriverEarningRecord.fromJson(Map<String, dynamic>.from(r)))
            .toList();
      }
      final payRows = await _request(
        'GET',
        '/rest/v1/payments',
        requireAuth: true,
        query: {'select': '*', 'order': 'created_at.desc', 'limit': '150'},
      );
      if (payRows is List) {
        payments = payRows
            .map((r) => PaymentRecord.fromJson(Map<String, dynamic>.from(r)))
            .toList();
      }
    } catch (_) {}

    try {
      final accRows = await _request(
        'GET',
        '/rest/v1/driver_payout_accounts',
        requireAuth: true,
        query: {'select': '*', 'order': 'created_at.desc'},
      );
      final trfRows = await _request(
        'GET',
        '/rest/v1/razorpay_transfers',
        requireAuth: true,
        query: {'select': '*', 'order': 'created_at.desc', 'limit': '150'},
      );
      final setRows = await _request(
        'GET',
        '/rest/v1/driver_daily_settlements',
        requireAuth: true,
        query: {'select': '*', 'order': 'settlement_date.desc', 'limit': '100'},
      );
      routeSchemaReady = true;
      if (accRows is List) {
        payoutAccounts = accRows
            .map((r) => DriverPayoutAccount.fromJson(Map<String, dynamic>.from(r)))
            .toList();
      }
      if (trfRows is List) {
        transfers = trfRows
            .map((r) => RazorpayTransferRecord.fromJson(Map<String, dynamic>.from(r)))
            .toList();
      }
      if (setRows is List) {
        dailySettlements = setRows
            .map((r) => DriverDailySettlement.fromJson(Map<String, dynamic>.from(r)))
            .toList();
      }
      try {
        final kycRows = await _request(
          'GET',
          '/rest/v1/driver_kyc_verifications',
          requireAuth: true,
          query: {'select': '*', 'order': 'created_at.desc'},
        );
        if (kycRows is List) {
          driverKycs = kycRows
              .map((r) =>
                  DriverKycVerification.fromJson(Map<String, dynamic>.from(r)))
              .toList();
        }
        final pStlRows = await _request(
          'GET',
          '/rest/v1/platform_settlements',
          requireAuth: true,
          query: {'select': '*', 'order': 'settled_at.desc', 'limit': '50'},
        );
        if (pStlRows is List) {
          platformSettlements = pStlRows
              .map((r) =>
                  PlatformSettlementRecord.fromJson(Map<String, dynamic>.from(r)))
              .toList();
        }
      } catch (_) {}
    } catch (_) {}

    final payByBooking = {
      for (final p in payments)
        if (p.bookingId != null) p.bookingId!: p,
    };

    final quoteByBooking = <String, BookingPriceQuote>{};
    if (pricingSchemaReady) {
      try {
        final qRows = await _request(
          'GET',
          '/rest/v1/booking_price_quotes',
          requireAuth: true,
          query: {
            'select': '*',
            'booking_id': 'not.is.null',
            'order': 'created_at.desc',
            'limit': '200',
          },
        );
        if (qRows is List) {
          for (final q in qRows) {
            final parsed =
                BookingPriceQuote.fromJson(Map<String, dynamic>.from(q));
            if (parsed.bookingId != null) {
              quoteByBooking[parsed.bookingId!] = parsed;
            }
          }
        }
      } catch (_) {}
    }

    final profiles = profilesRaw
        .map((r) => UserProfile.fromJson(Map<String, dynamic>.from(r)))
        .toList();
    final profileMap = {for (final p in profiles) p.id: p};

    final customers = profiles.where((p) => p.role == 'customer').toList();
    final drivers = driversRaw.map((r) {
      final map = Map<String, dynamic>.from(r);
      return DriverProfile.fromJson(map, profileMap[map['user_id']?.toString()]);
    }).toList();
    final driverMap = {for (final d in drivers) d.id: d};

    final services = servicesRaw
        .map((r) => TowingServiceItem.fromJson(Map<String, dynamic>.from(r)))
        .toList();

    final bookings = bookingsRaw.map((r) {
      final map = Map<String, dynamic>.from(r);
      final bid = map['id'].toString();
      final cust = profileMap[map['customer_id']?.toString()];
      final drv = driverMap[map['driver_id']?.toString()];
      return BookingRecord.fromJson(
        map,
        customerName: cust?.fullName ?? 'Customer',
        customerPhone:
            (cust?.phone.isNotEmpty == true ? cust!.phone : cust?.email) ?? '-',
        driverName: drv?.fullName,
        driverVehicle:
            drv != null ? '${drv.vehicleType} • ${drv.vehicleNumber}' : null,
        quote: quoteByBooking[bid],
        payment: payByBooking[bid],
      );
    }).toList();

    return (
      customers: customers,
      drivers: drivers,
      services: services,
      bookings: bookings,
      platformSettings: platformSettings,
      servicePricing: servicePricing,
      driverEarnings: driverEarnings,
      payments: payments,
      payoutAccounts: payoutAccounts,
      driverKycs: driverKycs,
      transfers: transfers,
      dailySettlements: dailySettlements,
      platformSettlements: platformSettlements,
      pricingSchemaReady: pricingSchemaReady,
      routeSchemaReady: routeSchemaReady,
    );
  }

  Future<void> adminSetAccountStatus(String userId, String nextStatus) async {
    await _request(
      'PATCH',
      '/rest/v1/profiles',
      requireAuth: true,
      query: {'id': 'eq.$userId'},
      body: {'account_status': nextStatus},
    );
  }

  Future<void> adminSetDriverVerification(
    String driverId,
    String verificationStatus,
  ) async {
    await _request(
      'PATCH',
      '/rest/v1/drivers',
      requireAuth: true,
      query: {'id': 'eq.$driverId'},
      body: {'verification_status': verificationStatus},
    );
  }

  Future<void> adminUpdateBookingStatus(
    String bookingId,
    String nextStatus,
  ) async {
    await _request(
      'PATCH',
      '/rest/v1/bookings',
      requireAuth: true,
      query: {'id': 'eq.$bookingId'},
      body: {'status': nextStatus},
    );
  }

  Future<void> adminToggleService(String serviceId, bool isActive) async {
    await _request(
      'PATCH',
      '/rest/v1/services',
      requireAuth: true,
      query: {'id': 'eq.$serviceId'},
      body: {'is_active': isActive},
    );
  }

  Future<TowingServiceItem> adminSaveService({
    String? id,
    required String serviceName,
    required String description,
    required String etaLabel,
    required bool isActive,
  }) async {
    final body = {
      'service_name': serviceName.trim(),
      'description': description.trim(),
      'eta_label': etaLabel.trim(),
      'is_active': isActive,
    };
    final res = id == null
        ? await _request(
            'POST',
            '/rest/v1/services',
            requireAuth: true,
            extraHeaders: {'Prefer': 'return=representation'},
            body: body,
          )
        : await _request(
            'PATCH',
            '/rest/v1/services',
            requireAuth: true,
            extraHeaders: {'Prefer': 'return=representation'},
            query: {'id': 'eq.$id'},
            body: body,
          );
    final list = res is List ? res : [res];
    return TowingServiceItem.fromJson(Map<String, dynamic>.from(list.first));
  }

  Future<void> adminUpdatePlatformSettings({
    required int commissionPercent,
    required bool cashEnabled,
    required bool razorpayEnabled,
    required bool razorpayRouteEnabled,
    required int quoteTtlMinutes,
    required String auditNote,
  }) async {
    await _request(
      'PATCH',
      '/rest/v1/platform_settings',
      requireAuth: true,
      query: {'id': 'eq.true'},
      body: {
        'commission_percent': commissionPercent,
        'cash_enabled': cashEnabled,
        'razorpay_enabled': razorpayEnabled,
        'razorpay_route_enabled': razorpayRouteEnabled,
        'quote_ttl_minutes': quoteTtlMinutes,
        'audit_note':
            auditNote.trim().isEmpty ? 'Mobile admin update' : auditNote.trim(),
      },
    );
  }

  Future<void> adminUpsertServicePricing({
    required String serviceId,
    required String vehicleCategory,
    required int baseFarePaise,
    required int includedDistanceKm,
    required int extraPerKmPaise,
    required int minimumFarePaise,
    List<AdditionalChargeOption> permittedAdditionalCharges = const [],
    bool active = true,
  }) async {
    await _request(
      'POST',
      '/rest/v1/rpc/admin_upsert_service_pricing',
      requireAuth: true,
      body: {
        'p_service_id': serviceId,
        'p_vehicle_category': vehicleCategory,
        'p_base_fare_paise': baseFarePaise,
        'p_included_distance_km': includedDistanceKm,
        'p_extra_per_km_paise': extraPerKmPaise,
        'p_minimum_fare_paise': minimumFarePaise,
        'p_permitted_additional_charges':
            permittedAdditionalCharges.map((e) => e.toJson()).toList(),
        'p_activate': active,
      },
    );
  }

  Future<void> adminSetPricingActive(String pricingId, bool active) async {
    await _request(
      'PATCH',
      '/rest/v1/service_pricing',
      requireAuth: true,
      query: {'id': 'eq.$pricingId'},
      body: {
        'is_active': active,
        'effective_until': active ? null : DateTime.now().toIso8601String(),
      },
    );
  }

  Future<Map<String, dynamic>> adminExecuteRouteTransfer(String bookingId) {
    return _invokeEdgeFunction('execute-route-transfer', {
      'bookingId': bookingId,
    });
  }

  Future<Map<String, dynamic>> adminGenerateDailySettlements([
    String? settlementDate,
  ]) {
    return _invokeEdgeFunction('generate-daily-settlements', {
      if (settlementDate != null) 'settlementDate': settlementDate,
    });
  }

  Future<Map<String, dynamic>> adminInitiateRazorpayRefund({
    required String paymentId,
    required String reason,
    int? amountPaise,
  }) {
    return _invokeEdgeFunction('initiate-razorpay-refund', {
      'paymentId': paymentId,
      'reason': reason,
      if (amountPaise != null) 'amountPaise': amountPaise,
    });
  }

  Future<void> adminMarkCashReconciled(String paymentId) async {
    await _request(
      'POST',
      '/rest/v1/rpc/admin_mark_cash_reconciled',
      requireAuth: true,
      body: {'p_payment_id': paymentId},
    );
  }

  Future<
      ({
        bool available,
        int? balancePaise,
        String? reason,
        List<PlatformSettlementRecord> settlements,
      })> adminSyncPlatformSettlements() async {
    final res = await _invokeEdgeFunction('sync-platform-settlements', {});
    final rawList = res['settlements'] is List ? res['settlements'] as List : const [];
    return (
      available: res['available'] == true,
      balancePaise: (res['balancePaise'] as num?)?.round(),
      reason: res['reason']?.toString() ?? res['balanceNote']?.toString(),
      settlements: rawList
          .map((e) => PlatformSettlementRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}
