import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:car_towing_flutter/core/app_theme.dart';
import 'package:car_towing_flutter/services/app_update_service.dart';
import 'package:car_towing_flutter/widgets/update_dialog.dart';

void main() {
  group('AppSemanticVersion', () {
    test('parses standard, v-prefixed, and build-suffixed versions', () {
      expect(AppSemanticVersion.tryParse('1.0.0')?.toString(), '1.0.0');
      expect(AppSemanticVersion.tryParse('v1.2.3+5')?.major, 1);
      expect(AppSemanticVersion.tryParse('v1.2.3+5')?.minor, 2);
      expect(AppSemanticVersion.tryParse('v1.2.3+5')?.patch, 3);
      expect(AppSemanticVersion.tryParse('v1.2.3+5')?.buildNumber, 5);
      expect(AppSemanticVersion.tryParse('invalid'), isNull);
    });

    test('compares major, minor, and patch accurately', () {
      final v100 = AppSemanticVersion.tryParse('1.0.0')!;
      final v101 = AppSemanticVersion.tryParse('1.0.1')!;
      final v110 = AppSemanticVersion.tryParse('1.1.0')!;
      final v200 = AppSemanticVersion.tryParse('2.0.0')!;

      expect(v101 > v100, isTrue);
      expect(v110 > v101, isTrue);
      expect(v200 > v110, isTrue);
      expect(v100 < v101, isTrue);
      expect(v100.compareTo(AppSemanticVersion.tryParse('1.0.0')!), 0);
    });
  });

  group('AppUpdateService.evaluateManifest', () {
    const manifest = AppUpdateManifest(
      latestVersion: '1.2.0',
      minimumSupportedVersion: '1.1.0',
      apkDownloadUrl:
          'https://github.com/yashpalgirase122/car-towing-app/releases/download/v1.2.0/app-release.apk',
      releaseNotes: 'Added live driver ETA and faster booking confirmation.',
      forceUpdate: false,
    );

    test('reports no update when installed equals latest', () async {
      final res = await AppUpdateService.evaluateManifest(
        currentVersion: '1.2.0',
        manifest: manifest,
        manualCheck: false,
      );
      expect(res.updateAvailable, isFalse);
      expect(res.shouldShowPrompt, isFalse);
    });

    test('detects optional update and suppresses repeated startup popup within 24h', () async {
      final now = DateTime.utc(2026, 12, 6, 12, 0);
      final first = await AppUpdateService.evaluateManifest(
        currentVersion: '1.1.0',
        manifest: manifest,
        manualCheck: false,
        now: now,
      );
      expect(first.updateAvailable, isTrue);
      expect(first.isMandatory, isFalse);
      expect(first.shouldShowPrompt, isTrue);

      final snoozed = await AppUpdateService.evaluateManifest(
        currentVersion: '1.1.0',
        manifest: manifest,
        manualCheck: false,
        snoozedVersion: '1.2.0',
        snoozedAt: now.subtract(const Duration(hours: 3)),
        now: now,
      );
      expect(snoozed.updateAvailable, isTrue);
      expect(snoozed.shouldShowPrompt, isFalse);

      final manual = await AppUpdateService.evaluateManifest(
        currentVersion: '1.1.0',
        manifest: manifest,
        manualCheck: true,
        snoozedVersion: '1.2.0',
        snoozedAt: now.subtract(const Duration(hours: 3)),
        now: now,
      );
      expect(manual.shouldShowPrompt, isTrue);
    });

    test('parses version_code & apk_sha256 and detects higher versionCode on same versionName', () async {
      final manifest = AppUpdateManifest.fromJson({
        'latest_version': '1.1.0',
        'version_code': 12,
        'minimum_supported_version': '1.0.0',
        'apk_download_url': 'https://github.com/yashpalgirase122/car-towing-app/releases/download/v1.1.0-b12/car-towing-app-v1.1.0.apk',
        'apk_sha256': 'ABCDEF123456',
        'release_notes': 'Automated release',
        'force_update': false,
      });

      expect(manifest.versionCode, 12);
      expect(manifest.apkSha256, 'abcdef123456');

      final res = await AppUpdateService.evaluateManifest(
        currentVersion: '1.1.0',
        currentVersionCode: 2,
        manifest: manifest,
        manualCheck: false,
      );
      expect(res.updateAvailable, isTrue);
      expect(res.isMandatory, isFalse);
      expect(res.shouldShowPrompt, isTrue);
    });

    test('enforces mandatory update when below minimum_supported_version', () async {
      final now = DateTime.utc(2026, 12, 6, 12, 0);
      final res = await AppUpdateService.evaluateManifest(
        currentVersion: '1.0.0',
        manifest: manifest,
        manualCheck: false,
        snoozedVersion: '1.2.0',
        snoozedAt: now.subtract(const Duration(minutes: 10)),
        now: now,
      );
      expect(res.updateAvailable, isTrue);
      expect(res.isMandatory, isTrue);
      expect(res.shouldShowPrompt, isTrue);
    });
  });

  group('Security and APK validation', () {
    test('accepts only valid HTTPS URLs', () {
      expect(
        AppUpdateService.isValidHttpsUrl(
          'https://github.com/yashpalgirase122/car-towing-app/releases/latest/download/app-release.apk',
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isValidHttpsUrl('http://example.com/app-release.apk'),
        isFalse,
      );
      expect(AppUpdateService.isValidHttpsUrl(''), isFalse);
    });

    test('rejects non-HTTPS download URL cleanly', () async {
      final token = UpdateCancelToken();
      await expectLater(
        AppUpdateService.instance.downloadAndVerifyApk(
          'http://insecure.example.com/app-release.apk',
          onProgress: (_, __, ___) {},
          cancelToken: token,
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('checks ZIP/APK magic bytes', () {
      expect(AppUpdateService.isApkZipMagicHeader([0x50, 0x4B, 0x03, 0x04]), isTrue);
      expect(AppUpdateService.isApkZipMagicHeader([0x3C, 0x68, 0x74, 0x6D]), isFalse);
    });
  });

  group('AppUpdateDialog UI', () {
    testWidgets('shows Update Now and Later for optional update', (tester) async {
      const result = AppUpdateCheckResult(
        currentVersion: '1.0.0',
        manifest: AppUpdateManifest(
          latestVersion: '1.1.0',
          minimumSupportedVersion: '1.0.0',
          apkDownloadUrl: 'https://example.com/app-release.apk',
          releaseNotes: 'Performance improvements and pickup map polish.',
          forceUpdate: false,
        ),
        updateAvailable: true,
        isMandatory: false,
        shouldShowPrompt: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildLightTheme(),
          home: const Scaffold(
            body: AppUpdateDialog(result: result),
          ),
        ),
      );

      expect(find.text('App Update Available'), findsOneWidget);
      expect(find.text('v1.0.0'), findsOneWidget);
      expect(find.text('v1.1.0'), findsOneWidget);
      expect(find.text('Update Now'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
    });

    testWidgets('renders blocking full-screen Update Required view when mandatory', (tester) async {
      const result = AppUpdateCheckResult(
        currentVersion: '1.0.0',
        manifest: AppUpdateManifest(
          latestVersion: '1.1.0',
          versionCode: 2,
          minimumSupportedVersion: '1.1.0',
          apkDownloadUrl: 'https://example.com/app-release.apk',
          releaseNotes: 'Critical security and pricing update.',
          forceUpdate: true,
        ),
        updateAvailable: true,
        isMandatory: true,
        shouldShowPrompt: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.buildLightTheme(),
          home: const UpdateRequiredScreen(result: result),
        ),
      );

      expect(find.text('Update Required to Continue'), findsOneWidget);
      expect(find.text('v1.1.0 (Build 2)'), findsOneWidget);
      expect(find.text('Update Now'), findsOneWidget);
      expect(find.text('Later'), findsNothing);
    });
  });
}
