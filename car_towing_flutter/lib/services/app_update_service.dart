import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/supabase_config.dart';
import 'native_bridge.dart';

class AppSemanticVersion implements Comparable<AppSemanticVersion> {
  const AppSemanticVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.buildNumber,
  });

  final int major;
  final int minor;
  final int patch;
  final int? buildNumber;

  static AppSemanticVersion? tryParse(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    if (cleaned.isEmpty) return null;

    final buildSplit = cleaned.split('+');
    final basePart = buildSplit.first.split('-').first.trim();
    final int? buildNum =
        buildSplit.length > 1 ? int.tryParse(buildSplit[1].trim()) : null;

    final segments = basePart.split('.');
    if (segments.isEmpty || segments.length > 3) return null;

    final major = int.tryParse(segments[0]);
    final minor = segments.length > 1 ? int.tryParse(segments[1]) : 0;
    final patch = segments.length > 2 ? int.tryParse(segments[2]) : 0;
    if (major == null || minor == null || patch == null) return null;
    if (major < 0 || minor < 0 || patch < 0) return null;

    return AppSemanticVersion(
      major: major,
      minor: minor,
      patch: patch,
      buildNumber: buildNum,
    );
  }

  @override
  int compareTo(AppSemanticVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    if (buildNumber != null && other.buildNumber != null) {
      return buildNumber!.compareTo(other.buildNumber!);
    }
    return 0;
  }

  bool operator >(AppSemanticVersion other) => compareTo(other) > 0;
  bool operator <(AppSemanticVersion other) => compareTo(other) < 0;
  bool operator >=(AppSemanticVersion other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppSemanticVersion &&
        other.major == major &&
        other.minor == minor &&
        other.patch == patch &&
        other.buildNumber == buildNumber;
  }

  @override
  int get hashCode => Object.hash(major, minor, patch, buildNumber);

  bool isSameBaseVersion(AppSemanticVersion other) =>
      major == other.major && minor == other.minor && patch == other.patch;

  @override
  String toString() =>
      buildNumber != null ? '$major.$minor.$patch+$buildNumber' : '$major.$minor.$patch';
}

class AppUpdateManifest {
  const AppUpdateManifest({
    required this.latestVersion,
    this.versionCode,
    required this.minimumSupportedVersion,
    required this.apkDownloadUrl,
    this.apkSha256,
    required this.releaseNotes,
    required this.forceUpdate,
  });

  final String latestVersion;
  final int? versionCode;
  final String minimumSupportedVersion;
  final String apkDownloadUrl;
  final String? apkSha256;
  final String releaseNotes;
  final bool forceUpdate;

  factory AppUpdateManifest.fromJson(Map<String, dynamic> json) {
    final latest = (json['latest_version'] ?? '').toString().trim();
    final rawCode = json['version_code'];
    final versionCode = rawCode is num
        ? rawCode.toInt()
        : int.tryParse((rawCode ?? '').toString().trim());
    final minVer =
        (json['minimum_supported_version'] ?? latest).toString().trim();
    final url = (json['apk_download_url'] ?? '').toString().trim();
    final shaRaw = (json['apk_sha256'] ?? '').toString().trim();
    final notes = (json['release_notes'] ?? '').toString().trim();
    final forceRaw = json['force_update'];
    final force = forceRaw == true || forceRaw?.toString().toLowerCase() == 'true';

    if (AppSemanticVersion.tryParse(latest) == null) {
      throw const FormatException('Invalid or missing latest_version in update manifest.');
    }
    if (AppSemanticVersion.tryParse(minVer) == null) {
      throw const FormatException(
          'Invalid minimum_supported_version in update manifest.');
    }

    return AppUpdateManifest(
      latestVersion: latest,
      versionCode: versionCode,
      minimumSupportedVersion: minVer,
      apkDownloadUrl: url,
      apkSha256: shaRaw.isEmpty ? null : shaRaw.toLowerCase(),
      releaseNotes: notes.isEmpty ? 'Bug fixes and performance improvements.' : notes,
      forceUpdate: force,
    );
  }
}

class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.currentVersion,
    required this.manifest,
    required this.updateAvailable,
    required this.isMandatory,
    required this.shouldShowPrompt,
  });

  final String currentVersion;
  final AppUpdateManifest manifest;
  final bool updateAvailable;
  final bool isMandatory;
  final bool shouldShowPrompt;
}

class UpdateCancelToken {
  bool _cancelled = false;
  HttpClientRequest? _activeRequest;
  HttpClient? _activeClient;

  bool get isCancelled => _cancelled;

  void attach(HttpClient client, HttpClientRequest request) {
    _activeClient = client;
    _activeRequest = request;
  }

  void cancel() {
    _cancelled = true;
    try {
      _activeRequest?.abort();
    } catch (_) {}
    try {
      _activeClient?.close(force: true);
    } catch (_) {}
  }
}

class AppUpdateService {
  AppUpdateService._();

  static final AppUpdateService instance = AppUpdateService._();

  static const String _snoozeKey = 'car_towing_update_snooze_v1';
  static const Duration _optionalSnoozeDuration = Duration(hours: 24);
  static const Duration _periodicMinInterval = Duration(minutes: 5);

  DateTime? _lastAutoCheckAt;

  static bool isValidHttpsUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty || trimmed.contains(' ')) return false;
    final uri = Uri.tryParse(trimmed);
    return uri != null &&
        uri.scheme.toLowerCase() == 'https' &&
        uri.host.isNotEmpty;
  }

  static bool isApkZipMagicHeader(List<int> bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04;
  }

  static Future<AppUpdateCheckResult> evaluateManifest({
    required String currentVersion,
    int? currentVersionCode,
    required AppUpdateManifest manifest,
    required bool manualCheck,
    String? snoozedVersion,
    DateTime? snoozedAt,
    DateTime? now,
  }) async {
    final currentSem = AppSemanticVersion.tryParse(currentVersion);
    final latestSem = AppSemanticVersion.tryParse(manifest.latestVersion);
    final minSem = AppSemanticVersion.tryParse(manifest.minimumSupportedVersion);

    if (currentSem == null || latestSem == null || minSem == null) {
      return AppUpdateCheckResult(
        currentVersion: currentVersion,
        manifest: manifest,
        updateAvailable: false,
        isMandatory: false,
        shouldShowPrompt: false,
      );
    }

    final belowMinimum = currentSem < minSem;
    final newerSem = latestSem > currentSem;
    final newerCode = manifest.versionCode != null &&
        currentVersionCode != null &&
        latestSem.isSameBaseVersion(currentSem) &&
        manifest.versionCode! > currentVersionCode;
    final updateAvailable = newerSem || newerCode || belowMinimum;
    final isMandatory = manifest.forceUpdate || belowMinimum;

    if (!updateAvailable) {
      return AppUpdateCheckResult(
        currentVersion: currentVersion,
        manifest: manifest,
        updateAvailable: false,
        isMandatory: false,
        shouldShowPrompt: false,
      );
    }

    var suppressed = false;
    if (!manualCheck &&
        !isMandatory &&
        snoozedVersion == manifest.latestVersion &&
        snoozedAt != null) {
      final elapsed = (now ?? DateTime.now()).difference(snoozedAt);
      if (elapsed < _optionalSnoozeDuration) {
        suppressed = true;
      }
    }

    return AppUpdateCheckResult(
      currentVersion: currentVersion,
      manifest: manifest,
      updateAvailable: true,
      isMandatory: isMandatory,
      shouldShowPrompt: !suppressed,
    );
  }

  Future<AppUpdateCheckResult?> checkForUpdate({
    bool manual = false,
    bool forcePeriodic = false,
    String? manifestUrlOverride,
  }) async {
    if (!manual && !Platform.isAndroid) return null;
    if (!manual && !forcePeriodic && _lastAutoCheckAt != null) {
      if (DateTime.now().difference(_lastAutoCheckAt!) < _periodicMinInterval) {
        return null;
      }
    }
    if (!manual) _lastAutoCheckAt = DateTime.now();

    final targetUrl =
        (manifestUrlOverride ?? SupabaseAppConfig.updateManifestUrl).trim();
    if (!isValidHttpsUrl(targetUrl)) {
      if (manual) {
        throw const ApkInstallException(
          'INVALID_URL',
          'Update configuration URL must use HTTPS.',
        );
      }
      return null;
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse(targetUrl);
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 10));
      req.headers.set('Accept', 'application/json');
      req.headers.set('Cache-Control', 'no-cache');
      final res = await req.close().timeout(const Duration(seconds: 12));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        if (manual) {
          throw ApkInstallException(
            'HTTP_${res.statusCode}',
            'Unable to check updates (HTTP ${res.statusCode}).',
          );
        }
        return null;
      }

      final parsed = jsonDecode(body);
      if (parsed is! Map<String, dynamic>) {
        throw const FormatException('Update config must be a JSON object.');
      }

      final manifest = AppUpdateManifest.fromJson(parsed);
      final installed = await NativeBridge.getInstalledAppVersion();
      final snooze = await _readSnoozeState();

      return await evaluateManifest(
        currentVersion: installed.versionName,
        currentVersionCode: installed.versionCode,
        manifest: manifest,
        manualCheck: manual,
        snoozedVersion: snooze?.version,
        snoozedAt: snooze?.dismissedAt,
      );
    } on SocketException {
      if (manual) {
        throw const ApkInstallException(
          'OFFLINE',
          'No internet connection. Connect to Wi-Fi or mobile data and try again.',
        );
      }
      return null;
    } on TimeoutException {
      if (manual) {
        throw const ApkInstallException(
          'TIMEOUT',
          'Update check timed out. Please try again.',
        );
      }
      return null;
    } catch (err) {
      if (manual) rethrow;
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> snoozeVersion(String latestVersion) async {
    await NativeBridge.setString(
      _snoozeKey,
      jsonEncode({
        'version': latestVersion,
        'dismissed_at': DateTime.now().toIso8601String(),
      }),
    );
  }

  Future<({String version, DateTime dismissedAt})?> _readSnoozeState() async {
    final raw = await NativeBridge.getString(_snoozeKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final ver = (map['version'] ?? '').toString();
      final dt = DateTime.tryParse((map['dismissed_at'] ?? '').toString());
      if (ver.isEmpty || dt == null) return null;
      return (version: ver, dismissedAt: dt);
    } catch (_) {
      return null;
    }
  }

  Future<String> downloadAndVerifyApk(
    String apkDownloadUrl, {
    required void Function(double? progress, int receivedBytes, int? totalBytes)
        onProgress,
    required UpdateCancelToken cancelToken,
  }) async {
    if (!isValidHttpsUrl(apkDownloadUrl)) {
      throw const ApkInstallException(
        'INSECURE_URL',
        'Blocked non-HTTPS APK download URL. Only secure HTTPS downloads are permitted.',
      );
    }

    final storageDir = await NativeBridge.getUpdateStorageDir();
    final partFile = File('$storageDir/car-towing-update.apk.part');
    final finalFile = File('$storageDir/car-towing-update.apk');
    if (partFile.existsSync()) partFile.deleteSync();
    if (finalFile.existsSync()) finalFile.deleteSync();

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    IOSink? sink;
    try {
      Uri currentUri = Uri.parse(apkDownloadUrl.trim());
      HttpClientResponse? finalResponse;

      // Safely follow HTTPS redirects up to 5 hops (e.g. GitHub Releases CDN)
      for (int hop = 0; hop < 5; hop++) {
        if (cancelToken.isCancelled) {
          throw const ApkInstallException('CANCELLED', 'Download cancelled.');
        }
        if (!isValidHttpsUrl(currentUri.toString())) {
          throw const ApkInstallException(
            'INSECURE_REDIRECT',
            'Download redirected to a non-HTTPS URL and was blocked.',
          );
        }
        final req = await client.getUrl(currentUri);
        req.followRedirects = false;
        req.headers.set('Accept', 'application/vnd.android.package-archive, */*');
        cancelToken.attach(client, req);
        final res = await req.close();
        if (res.isRedirect) {
          final loc = res.headers.value(HttpHeaders.locationHeader);
          await res.drain<void>();
          if (loc == null || loc.isEmpty) {
            throw const ApkInstallException(
              'DOWNLOAD_FAILED',
              'Download server returned an invalid redirect.',
            );
          }
          currentUri = currentUri.resolve(loc);
          continue;
        }
        finalResponse = res;
        break;
      }

      if (finalResponse == null) {
        throw const ApkInstallException(
          'TOO_MANY_REDIRECTS',
          'Too many redirects while downloading APK.',
        );
      }

      if (finalResponse.statusCode < 200 || finalResponse.statusCode >= 300) {
        throw ApkInstallException(
          'HTTP_${finalResponse.statusCode}',
          'Failed to download APK (HTTP ${finalResponse.statusCode}).',
        );
      }

      final totalBytes =
          finalResponse.contentLength > 0 ? finalResponse.contentLength : null;
      var receivedBytes = 0;
      sink = partFile.openWrite();

      await for (final chunk in finalResponse) {
        if (cancelToken.isCancelled) {
          throw const ApkInstallException('CANCELLED', 'Download cancelled.');
        }
        sink.add(chunk);
        receivedBytes += chunk.length;
        final double? progress = (totalBytes != null && totalBytes > 0)
            ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
            : null;
        onProgress(progress, receivedBytes, totalBytes);
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (cancelToken.isCancelled) {
        throw const ApkInstallException('CANCELLED', 'Download cancelled.');
      }

      if (receivedBytes <= 0 || !partFile.existsSync()) {
        throw const ApkInstallException(
          'EMPTY_FILE',
          'Downloaded APK file is empty.',
        );
      }

      if (totalBytes != null && receivedBytes != totalBytes) {
        throw const ApkInstallException(
          'INCOMPLETE_DOWNLOAD',
          'Download finished incomplete. Please try again.',
        );
      }

      // Check ZIP/APK magic header (PK\x03\x04) before native PackageManager check
      final raf = await partFile.open(mode: FileMode.read);
      final header = await raf.read(4);
      await raf.close();
      if (!isApkZipMagicHeader(header)) {
        throw const ApkInstallException(
          'INVALID_APK',
          'Downloaded file is not a valid APK archive.',
        );
      }

      await partFile.rename(finalFile.path);
      return finalFile.path;
    } catch (err) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (partFile.existsSync()) partFile.deleteSync();
      } catch (_) {}
      if (err is ApkInstallException) rethrow;
      if (cancelToken.isCancelled) {
        throw const ApkInstallException('CANCELLED', 'Download cancelled.');
      }
      if (err is SocketException) {
        throw const ApkInstallException(
          'OFFLINE',
          'No internet connection during download. Check your connection and tap Retry Update.',
        );
      }
      if (err is TimeoutException) {
        throw const ApkInstallException(
          'TIMEOUT',
          'APK download timed out. Please retry on a stable connection.',
        );
      }
      throw ApkInstallException(
        'NETWORK_ERROR',
        'Download failed: ${err.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      client.close(force: true);
    }
  }
}
