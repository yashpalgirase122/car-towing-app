import 'dart:io';

import 'package:flutter/services.dart';

import '../core/supabase_config.dart';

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

class InstalledAppVersionInfo {
  const InstalledAppVersionInfo({
    required this.versionName,
    required this.versionCode,
    required this.packageName,
  });

  final String versionName;
  final int versionCode;
  final String packageName;
}

class ApkInstallException implements Exception {
  const ApkInstallException(this.code, this.message);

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
  static const MethodChannel _updaterChannel =
      MethodChannel('com.cartowing.app/updater');
  static const MethodChannel _razorpayChannel =
      MethodChannel('com.cartowing.app/razorpay');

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
        throw const GpsException(
          'GPS_ERROR',
          'Invalid GPS coordinates received.',
        );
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

  static Future<InstalledAppVersionInfo> getInstalledAppVersion() async {
    try {
      final raw = await _updaterChannel
          .invokeMapMethod<String, dynamic>('getAppVersionInfo');
      if (raw != null) {
        return InstalledAppVersionInfo(
          versionName: (raw['versionName'] ?? SupabaseAppConfig.appVersion)
              .toString(),
          versionCode:
              (raw['versionCode'] as num?)?.toInt() ?? SupabaseAppConfig.appBuildNumber,
          packageName:
              (raw['packageName'] ?? 'com.cartowing.car_towing_flutter')
                  .toString(),
        );
      }
    } catch (_) {
      // Fall back to compiled pubspec version in non-native tests
    }
    return const InstalledAppVersionInfo(
      versionName: SupabaseAppConfig.appVersion,
      versionCode: SupabaseAppConfig.appBuildNumber,
      packageName: 'com.cartowing.car_towing_flutter',
    );
  }

  static Future<String> getUpdateStorageDir() async {
    try {
      final dir =
          await _updaterChannel.invokeMethod<String>('getUpdateStorageDir');
      if (dir != null && dir.isNotEmpty) return dir;
    } catch (_) {
      // Fallback for non-Android unit tests
    }
    final fallbackDir = Directory('${Directory.systemTemp.path}/car_towing_updates');
    if (!fallbackDir.existsSync()) {
      fallbackDir.createSync(recursive: true);
    }
    return fallbackDir.path;
  }

  static Future<bool> canRequestPackageInstalls() async {
    if (!Platform.isAndroid) return false;
    try {
      final allowed =
          await _updaterChannel.invokeMethod<bool>('canRequestPackageInstalls');
      return allowed ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openUnknownAppsSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _updaterChannel.invokeMethod<bool>('openUnknownAppsSettings');
    } on PlatformException catch (ex) {
      throw ApkInstallException(
        ex.code,
        ex.message ?? 'Unable to open Install Unknown Apps settings.',
      );
    }
  }

  static Future<void> verifyAndInstallApk(
    String filePath, {
    int? expectedVersionCode,
    String? expectedSha256,
  }) async {
    if (!Platform.isAndroid) {
      throw const ApkInstallException(
        'UNSUPPORTED_PLATFORM',
        'Direct APK installation is only supported on Android devices.',
      );
    }
    try {
      await _updaterChannel.invokeMethod<bool>(
        'verifyAndInstallApk',
        {
          'filePath': filePath,
          if (expectedVersionCode != null)
            'expectedVersionCode': expectedVersionCode,
          if (expectedSha256 != null && expectedSha256.trim().isNotEmpty)
            'expectedSha256': expectedSha256.trim().toLowerCase(),
        },
      );
    } on PlatformException catch (ex) {
      throw ApkInstallException(
        ex.code,
        ex.message ?? 'Unable to launch Android package installer.',
      );
    }
  }

  static Future<Map<String, String>> openRazorpayTestCheckout({
    required String keyId,
    required String orderId,
    required int amountPaise,
    required String description,
    String? email,
    String? phone,
  }) async {
    if (!keyId.startsWith('rzp_test_')) {
      throw const ApkInstallException(
        'LIVE_KEY_BLOCKED',
        'Only Razorpay Test Mode (rzp_test_) is enabled.',
      );
    }
    try {
      final res = await _razorpayChannel.invokeMapMethod<String, dynamic>(
        'openCheckout',
        {
          'keyId': keyId,
          'orderId': orderId,
          'amountPaise': amountPaise,
          'description': description,
          'email': email ?? '',
          'phone': phone ?? '',
        },
      );
      if (res == null) {
        throw const ApkInstallException('PAYMENT_CANCELLED', 'Payment cancelled.');
      }
      return {
        'razorpay_payment_id': (res['razorpay_payment_id'] ?? '').toString(),
        'razorpay_order_id': (res['razorpay_order_id'] ?? '').toString(),
        'razorpay_signature': (res['razorpay_signature'] ?? '').toString(),
      };
    } on PlatformException catch (ex) {
      throw ApkInstallException(
        ex.code,
        ex.message ?? 'Payment checkout failed.',
      );
    } on MissingPluginException {
      throw const ApkInstallException(
        'UNSUPPORTED_PLATFORM',
        'In-app Razorpay checkout is supported on Android builds.',
      );
    }
  }
}
