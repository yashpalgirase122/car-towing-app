import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/app_models.dart';
import 'supabase_service.dart';

class BookingNotificationPayload {
  const BookingNotificationPayload({
    required this.bookingId,
    required this.eventType,
    this.bookingCode,
    this.pickupLocation,
    this.dropLocation,
    this.distance,
    this.estimatedFare,
    this.driverShare,
    this.paymentMethod,
    this.vehicleType,
    this.carModel,
    this.driverName,
    this.driverVehicle,
    this.title,
    this.body,
  });

  final String bookingId;
  final String eventType; // 'new_booking' | 'driver_assigned' | 'booking_taken'
  final String? bookingCode;
  final String? pickupLocation;
  final String? dropLocation;
  final String? distance;
  final String? estimatedFare;
  final String? driverShare;
  final String? paymentMethod;
  final String? vehicleType;
  final String? carModel;
  final String? driverName;
  final String? driverVehicle;
  final String? title;
  final String? body;

  static BookingNotificationPayload? fromMap(
    Map<String, dynamic> raw, {
    String? title,
    String? body,
  }) {
    final bookingId = (raw['booking_id'] ?? raw['bookingId'] ?? '').toString().trim();
    if (bookingId.isEmpty) return null;
    final eventType =
        (raw['event_type'] ?? raw['eventType'] ?? 'new_booking').toString().trim();
    return BookingNotificationPayload(
      bookingId: bookingId,
      eventType: eventType.isEmpty ? 'new_booking' : eventType,
      bookingCode: raw['booking_code']?.toString(),
      pickupLocation: raw['pickup_location']?.toString(),
      dropLocation: raw['drop_location']?.toString(),
      distance: raw['distance']?.toString(),
      estimatedFare: raw['estimated_fare']?.toString(),
      driverShare: raw['driver_share']?.toString(),
      paymentMethod: raw['payment_method']?.toString(),
      vehicleType: raw['vehicle_type']?.toString(),
      carModel: raw['car_model']?.toString(),
      driverName: raw['driver_name']?.toString(),
      driverVehicle: raw['driver_vehicle']?.toString(),
      title: title ?? raw['title']?.toString(),
      body: body ?? raw['body']?.toString(),
    );
  }
}

class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();
  static const MethodChannel _channel =
      MethodChannel('com.cartowing.app/notifications');

  final StreamController<BookingNotificationPayload> _openedCtrl =
      StreamController<BookingNotificationPayload>.broadcast();
  final StreamController<BookingNotificationPayload> _foregroundCtrl =
      StreamController<BookingNotificationPayload>.broadcast();

  Stream<BookingNotificationPayload> get openedStream => _openedCtrl.stream;
  Stream<BookingNotificationPayload> get foregroundStream =>
      _foregroundCtrl.stream;

  BookingNotificationPayload? _pendingOpened;
  String? _activeFcmToken;
  UserProfile? _activeProfile;
  DriverProfile? _activeDriver;
  bool _handlerBound = false;

  String? get activeFcmToken => _activeFcmToken;

  BookingNotificationPayload? consumePendingNotification() {
    final pending = _pendingOpened;
    _pendingOpened = null;
    return pending;
  }

  void _bindHandler() {
    if (_handlerBound) return;
    _handlerBound = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onTokenRefresh':
          final args = call.arguments;
          if (args is Map) {
            final token = args['token']?.toString().trim();
            if (token != null && token.isNotEmpty) {
              _activeFcmToken = token;
              await _syncTokenToBackend(token);
            }
          }
          break;
        case 'onForegroundNotification':
          final args = call.arguments;
          if (args is Map) {
            final map = Map<String, dynamic>.from(args);
            final dataRaw = map['data'] is Map
                ? Map<String, dynamic>.from(map['data'] as Map)
                : <String, dynamic>{};
            final parsed = BookingNotificationPayload.fromMap(
              dataRaw,
              title: map['title']?.toString(),
              body: map['body']?.toString(),
            );
            if (parsed != null) {
              _foregroundCtrl.add(parsed);
            }
          }
          break;
        case 'onNotificationOpened':
          final args = call.arguments;
          if (args is Map) {
            final parsed = BookingNotificationPayload.fromMap(
              Map<String, dynamic>.from(args),
            );
            if (parsed != null) {
              _pendingOpened = parsed;
              _openedCtrl.add(parsed);
            }
          }
          break;
      }
    });
  }

  Future<void> initializeForSession(
    UserProfile profile, {
    DriverProfile? driver,
  }) async {
    _activeProfile = profile;
    _activeDriver = driver;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _bindHandler();

    try {
      await _channel.invokeMethod<bool>('requestPermission');
    } catch (_) {}

    try {
      final tokenRes = await _channel.invokeMapMethod<String, dynamic>('getFcmToken');
      if (tokenRes != null && tokenRes['available'] == true) {
        final token = tokenRes['token']?.toString().trim();
        if (token != null && token.isNotEmpty) {
          _activeFcmToken = token;
          await _syncTokenToBackend(token);
        }
      }
    } catch (_) {}

    try {
      final initial =
          await _channel.invokeMapMethod<String, dynamic>('getInitialNotification');
      if (initial != null) {
        final parsed = BookingNotificationPayload.fromMap(initial);
        if (parsed != null) {
          _pendingOpened = parsed;
          _openedCtrl.add(parsed);
        }
      }
    } catch (_) {}
  }

  Future<void> _syncTokenToBackend(String token) async {
    final profile = _activeProfile;
    if (profile == null) return;
    try {
      await SupabaseService.instance.registerPushToken(
        userId: profile.id,
        driverId: _activeDriver?.id,
        role: profile.role,
        fcmToken: token,
      );
    } catch (_) {}
  }

  Future<void> showLocalBookingAlert({
    required String title,
    required String body,
    required Map<String, String> data,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod('showLocalNotification', {
        'title': title,
        'body': body,
        'data': data,
      });
    } catch (_) {}
  }

  Future<void> clearSessionToken() async {
    final tok = _activeFcmToken;
    _activeProfile = null;
    _activeDriver = null;
    _pendingOpened = null;
    if (tok != null && tok.isNotEmpty) {
      try {
        await SupabaseService.instance.deactivatePushToken(tok);
      } catch (_) {}
    }
    _activeFcmToken = null;
  }
}
