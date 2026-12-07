import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../services/app_update_service.dart';
import '../services/native_bridge.dart';
import 'brand_widgets.dart';

class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.result,
    this.fullScreen = false,
  });

  final AppUpdateCheckResult result;
  final bool fullScreen;

  static Future<void> show(
    BuildContext context, {
    required AppUpdateCheckResult result,
  }) async {
    if (result.isMandatory) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => UpdateRequiredScreen(result: result),
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => AppUpdateDialog(result: result),
    );
  }

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class UpdateRequiredScreen extends StatelessWidget {
  const UpdateRequiredScreen({super.key, required this.result});

  final AppUpdateCheckResult result;

  @override
  Widget build(BuildContext context) {
    return AppUpdateDialog(result: result, fullScreen: true);
  }
}

enum _UpdatePhase {
  prompt,
  downloading,
  needsPermission,
  readyToInstall,
  error,
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  _UpdatePhase _phase = _UpdatePhase.prompt;
  double? _progress;
  int _receivedBytes = 0;
  int? _totalBytes;
  String? _downloadedApkPath;
  String? _statusError;
  UpdateCancelToken? _cancelToken;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  String _formatMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  Future<void> _startDownloadAndInstall() async {
    final token = UpdateCancelToken();
    setState(() {
      _cancelToken = token;
      _phase = _UpdatePhase.downloading;
      _progress = 0;
      _receivedBytes = 0;
      _totalBytes = null;
      _statusError = null;
    });

    try {
      final path = await AppUpdateService.instance.downloadAndVerifyApk(
        widget.result.manifest.apkDownloadUrl,
        cancelToken: token,
        onProgress: (progress, received, total) {
          if (!mounted) return;
          setState(() {
            _progress = progress;
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );
      if (!mounted) return;
      _downloadedApkPath = path;
      await _attemptLaunchInstaller();
    } on ApkInstallException catch (err) {
      if (!mounted) return;
      if (err.code == 'CANCELLED') {
        setState(() {
          _phase = _UpdatePhase.prompt;
          _statusError = null;
        });
      } else {
        setState(() {
          _phase = _UpdatePhase.error;
          _statusError = err.message;
        });
      }
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _statusError = err.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _attemptLaunchInstaller() async {
    final path = _downloadedApkPath;
    if (path == null) return;

    final canInstall = await NativeBridge.canRequestPackageInstalls();
    if (!mounted) return;

    if (!canInstall) {
      setState(() {
        _phase = _UpdatePhase.needsPermission;
        _statusError = null;
      });
      return;
    }

    try {
      await NativeBridge.verifyAndInstallApk(
        path,
        expectedVersionCode: widget.result.manifest.versionCode,
        expectedSha256: widget.result.manifest.apkSha256,
      );
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.readyToInstall;
        _statusError = null;
      });
    } on ApkInstallException catch (err) {
      if (!mounted) return;
      if (err.code == 'INSTALL_PERMISSION_REQUIRED') {
        setState(() {
          _phase = _UpdatePhase.needsPermission;
          _statusError = err.message;
        });
      } else {
        setState(() {
          _phase = _UpdatePhase.error;
          _statusError = err.message;
        });
      }
    }
  }

  Future<void> _handleLater() async {
    await AppUpdateService.instance
        .snoozeVersion(widget.result.manifest.latestVersion);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.result.manifest;
    final mandatory = widget.result.isMandatory;

    final versionSubtitle = m.versionCode != null
        ? 'v${m.latestVersion} (Build ${m.versionCode})'
        : 'v${m.latestVersion}';

    final versionCard = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Installed Version',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
              Text('v${widget.result.currentVersion}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 12.5)),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Latest Version',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
              StatusPill(label: versionSubtitle),
            ],
          ),
        ],
      ),
    );

    final statusSection = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        versionCard,
        const SizedBox(height: 12),
        const Text(
          "What's New",
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13,
            color: AppColors.navy900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          m.releaseNotes,
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.textPrimary,
            height: 1.4,
          ),
        ),
        if (_phase == _UpdatePhase.downloading) ...[
          const SizedBox(height: 14),
          LinearProgressIndicator(
            value: _progress,
            color: AppColors.orange500,
            backgroundColor: AppColors.orangeSoft,
            minHeight: 7,
            borderRadius: BorderRadius.circular(999),
          ),
          const SizedBox(height: 8),
          Text(
            _totalBytes != null
                ? 'Downloading APK: ${_formatMb(_receivedBytes)} / ${_formatMb(_totalBytes!)} MB (${((_progress ?? 0) * 100).round()}%)'
                : 'Downloading APK: ${_formatMb(_receivedBytes)} MB...',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.navy900,
            ),
          ),
        ] else if (_phase == _UpdatePhase.needsPermission) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warningBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'APK verified! Tap "Open Settings" and enable "Allow from this source" under Install Unknown Apps, then return and tap "Install APK".',
              style: TextStyle(
                color: AppColors.warningText,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ] else if (_phase == _UpdatePhase.readyToInstall) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.successBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'Android Package Installer opened. Follow the system prompt to complete the update.',
              style: TextStyle(
                color: AppColors.successText,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ] else if (_phase == _UpdatePhase.error && _statusError != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.dangerBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _statusError!,
              style: const TextStyle(
                color: AppColors.dangerText,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );

    final actionButtons = <Widget>[
      if (_phase == _UpdatePhase.downloading)
        TextButton(
          onPressed: () => _cancelToken?.cancel(),
          child: const Text('Cancel Download'),
        )
      else if (_phase == _UpdatePhase.needsPermission) ...[
        if (!mandatory)
          TextButton(
            onPressed: _handleLater,
            child: const Text('Later'),
          ),
        OutlinedButton(
          onPressed: () => NativeBridge.openUnknownAppsSettings(),
          child: const Text('Open Settings'),
        ),
        FilledButton(
          onPressed: _attemptLaunchInstaller,
          child: const Text('Install APK'),
        ),
      ] else ...[
        if (!mandatory)
          TextButton(
            onPressed: _handleLater,
            child: const Text('Later'),
          ),
        FilledButton(
          onPressed: _phase == _UpdatePhase.readyToInstall
              ? _attemptLaunchInstaller
              : _startDownloadAndInstall,
          child: Text(
            _phase == _UpdatePhase.error
                ? 'Retry Update'
                : _phase == _UpdatePhase.readyToInstall
                    ? 'Reopen Installer'
                    : 'Update Now',
          ),
        ),
      ],
    ];

    if (widget.fullScreen || mandatory) {
      return PopScope(
        canPop: false,
        child: Scaffold(
          backgroundColor: AppColors.surfaceBg,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  const Row(
                    children: [
                      BrandLogoBadge(size: 48),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'CAR TOWING APP',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: AppColors.orange600,
                              ),
                            ),
                            Text(
                              'Update Required to Continue',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: AppColors.navy900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'A newer mandatory version of CAR TOWING APP is required before continuing. Your active login session and account data will be preserved.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: statusSection,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final btn in actionButtons) ...[
                    btn,
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return PopScope(
      canPop: _phase != _UpdatePhase.downloading,
      child: AlertDialog(
        backgroundColor: AppColors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
        contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        title: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppColors.navy900,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.system_update_alt_rounded,
                color: AppColors.orange500,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'App Update Available',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy900,
                    ),
                  ),
                  Text(
                    'CAR TOWING APP',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.orange600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(child: statusSection),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        actions: actionButtons,
      ),
    );
  }
}
