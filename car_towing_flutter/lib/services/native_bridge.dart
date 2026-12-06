import 'package:flutter/services.dart';

class GpsFix {
  const GpsFix({
    required this.lat,
    required this.lng,
    this.accuracy,
  });

  final double lat;
  final double lng;
  final double? accuracy;
}

class GpsException implements Exception {
  const GpsException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

class NativeBridge {
  NativeBridge._();

  static const MethodChannel _storageChannel =
      MethodChannel('com.cartowing.app/storage');
  static const MethodChannel _locationChannel =
      MethodChannel('com.cartowing.app/location');

  static final Map<String, String> _memoryFallback = {};

  static Future<String?> getString(String key) async {
    try {
      final value =
          await _storageChannel.invokeMethod<String>('getString', {'key': key});
      if (value != null) _memoryFallback[key] = value;
      return value;
    } on MissingPluginException {
      return _memoryFallback[key];
    } catch (_) {
      return _memoryFallback[key];
    }
  }

  static Future<void> setString(String key, String value) async {
    _memoryFallback[key] = value;
    try {
      await _storageChannel.invokeMethod<bool>('setString', {
        'key': key,
        'value': value,
      });
    } on MissingPluginException {
      // Fallback already recorded for non-mobile test environments
    } catch (_) {
      // Ignore native bridge error after updating fallback
    }
  }

  static Future<void> remove(String key) async {
    _memoryFallback.remove(key);
    try {
      await _storageChannel.invokeMethod<bool>('remove', {'key': key});
    } on MissingPluginException {
      // No-op in headless widget tests
    } catch (_) {
      // Ignore native bridge error
    }
  }

  static Future<GpsFix> getCurrentLocation() async {
    try {
      final raw = await _locationChannel
          .invokeMapMethod<String, dynamic>('getCurrentLocation');
      if (raw == null) {
        throw const GpsException(
          'GPS_ERROR',
          'Unable to read GPS coordinates.',
        );
      }
      final lat = (raw['lat'] as num?)?.toDouble();
      final lng = (raw['lng'] as num?)?.toDouble();
      final acc = (raw['accuracy'] as num?)?.toDouble();
      if (lat == null || lng == null || lat.isNaN || lng.isNaN) {
        throw const GpsException('GPS_ERROR', 'Invalid GPS coordinates received.');
      }
      return GpsFix(lat: lat, lng: lng, accuracy: acc);
    } on PlatformException catch (ex) {
      throw GpsException(
        ex.code,
        ex.message ?? 'Unable to read GPS location. Please try again.',
      );
    } on MissingPluginException {
      throw const GpsException(
        'UNSUPPORTED',
        'GPS hardware channel is only available on Android and iOS devices.',
      );
    }
  }
}
