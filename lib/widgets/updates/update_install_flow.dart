/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart'
    show LinearProgressIndicator, Theme, showDialog;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'package:musify/services/updates/update_download_service.dart';
import 'package:musify/services/updates/update_format.dart';
import 'package:musify/services/updates/update_installer.dart';
import 'package:musify/services/updates/update_models.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/url_launcher.dart';

enum UpdateDownloadDialogAction { cancelled, later, install }

/// Coordinates the in-app Android APK download + install flow.
///
/// On Android the APK is streamed into app-private storage with progress,
/// resume and retry, then handed to Android's package installer through a
/// `FileProvider` URI. Other platforms keep the previous browser download
/// fallback.
class UpdateInstallFlow {
  UpdateInstallFlow._();

  static Future<void> downloadAndInstall(
    BuildContext context,
    UpdateCheckResult result,
  ) async {
    if (!isAndroidPlatform) {
      final url = result.downloadUrl.isNotEmpty
          ? result.downloadUrl
          : result.release.pageUrl;
      await _openExternal(context, url);
      return;
    }

    final existing = UpdateDownloadService.instance.refreshDownloaded();
    if (existing != null &&
        existing.version == cleanVersion(result.release.version)) {
      await installDownloaded(context, existing);
      return;
    }

    final asset = result.preferredAsset;
    if (asset == null || asset.downloadUrl.isEmpty) {
      await _openExternal(context, result.release.pageUrl);
      return;
    }

    final action = await showDialog<UpdateDownloadDialogAction>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          UpdateDownloadDialog(release: result.release, asset: asset),
    );
    if (!context.mounted) return;

    if (action == UpdateDownloadDialogAction.install) {
      final downloaded = UpdateDownloadService.instance.downloadedFor(
        result.release.version,
      );
      if (downloaded != null) {
        await installDownloaded(context, downloaded);
      } else if (context.mounted) {
        showToast(
          context,
          'The update file is no longer available. Download it again.',
        );
      }
    }
  }

  /// Hands a downloaded APK to Android's package installer.
  static Future<void> installDownloaded(
    BuildContext context,
    DownloadedUpdate update,
  ) async {
    if (!isAndroidPlatform) {
      if (context.mounted) {
        showToast(context, 'In-app install is only available on Android.');
      }
      return;
    }
    final result = await UpdateInstaller.instance.install(update);
    if (!context.mounted) return;
    switch (result.outcome) {
      case UpdateInstallOutcome.launched:
        showToast(context, 'Opening Android installer…');
      case UpdateInstallOutcome.permissionRequired:
        showToast(
          context,
          result.message ??
              'Allow FluentMusic to install unknown apps, then try again.',
          duration: const Duration(seconds: 5),
        );
      case UpdateInstallOutcome.failed:
      case UpdateInstallOutcome.unavailable:
        showToast(
          context,
          result.message ?? 'Could not open the Android installer.',
          duration: const Duration(seconds: 4),
        );
    }
  }

  static Future<void> _openExternal(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      if (context.mounted) {
        showToast(context, 'Could not open the download link.');
      }
      return;
    }
    try {
      await launchURL(uri);
    } catch (_) {
      if (context.mounted) {
        showToast(context, 'Could not open the download link.');
      }
    }
  }
}

enum _DialogPhase { downloading, ready, error }

/// Glass dialog with live download progress, retry and install actions.
class UpdateDownloadDialog extends StatefulWidget {
  const UpdateDownloadDialog({
    required this.release,
    required this.asset,
    super.key,
  });

  final UpdateRelease release;
  final UpdateAsset asset;

  @override
  State<UpdateDownloadDialog> createState() => _UpdateDownloadDialogState();
}

class _UpdateDownloadDialogState extends State<UpdateDownloadDialog> {
  _DialogPhase _phase = _DialogPhase.downloading;
  UpdateDownloadProgress? _latestProgress;
  String _errorMessage = '';
  DownloadedUpdate? _downloaded;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    UpdateDownloadService.instance.progress.addListener(_onProgress);
    unawaited(_startDownload());
  }

  @override
  void dispose() {
    UpdateDownloadService.instance.progress.removeListener(_onProgress);
    super.dispose();
  }

  void _onProgress() {
    if (!mounted || _phase != _DialogPhase.downloading) return;
    final value = UpdateDownloadService.instance.progress.value;
    if (identical(value, _latestProgress)) return;
    setState(() => _latestProgress = value);
  }

  Future<void> _startDownload() async {
    if (mounted) {
      setState(() {
        _phase = _DialogPhase.downloading;
        _errorMessage = '';
        _latestProgress = UpdateDownloadService.instance.progress.value;
      });
    }
    try {
      final update = await UpdateDownloadService.instance.download(
        widget.release,
        widget.asset,
      );
      if (!mounted) return;
      setState(() {
        _downloaded = update;
        _phase = _DialogPhase.ready;
      });
    } on UpdateDownloadCancelledException {
      // Cancel and system back dismiss the dialog separately.
    } on UpdateDownloadException catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = _DialogPhase.error;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _DialogPhase.error;
        _errorMessage = 'Download failed. Check your connection and try again.';
      });
    }
  }

  Future<void> _cancel() async {
    if (_closing) return;
    _closing = true;
    if (_phase == _DialogPhase.downloading) {
      await UpdateDownloadService.instance.cancel();
    }
    if (mounted) {
      Navigator.of(context).pop(UpdateDownloadDialogAction.cancelled);
    }
  }

  void _close(UpdateDownloadDialogAction action) {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop(action);
  }

  @override
  Widget build(BuildContext context) {
    final version = cleanVersion(widget.release.version);
    final String title;
    final String message;
    final List<GlassDialogAction> actions;
    Widget? content;

    switch (_phase) {
      case _DialogPhase.downloading:
        title = 'Downloading update';
        message = 'FluentMusic v$version';
        content = _buildProgress(context);
        actions = [
          GlassDialogAction(
            label: 'Cancel',
            onPressed: () => unawaited(_cancel()),
          ),
        ];
      case _DialogPhase.ready:
        final sizeLabel = _downloaded == null
            ? ''
            : ' (${formatBytes(_downloaded!.sizeBytes)})';
        title = 'Update ready';
        message =
            'FluentMusic v$version was downloaded$sizeLabel. Install it now to finish updating.';
        actions = [
          GlassDialogAction(
            label: 'Later',
            onPressed: () => _close(UpdateDownloadDialogAction.later),
          ),
          GlassDialogAction(
            label: 'Install update',
            isPrimary: true,
            onPressed: () => _close(UpdateDownloadDialogAction.install),
          ),
        ];
      case _DialogPhase.error:
        title = 'Download failed';
        message = _errorMessage;
        actions = [
          GlassDialogAction(
            label: 'Close',
            onPressed: () => _close(UpdateDownloadDialogAction.cancelled),
          ),
          GlassDialogAction(
            label: 'Retry',
            isPrimary: true,
            onPressed: () => unawaited(_startDownload()),
          ),
        ];
    }

    return PopScope<UpdateDownloadDialogAction>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_phase == _DialogPhase.downloading) {
          unawaited(_cancel());
        } else if (_phase == _DialogPhase.ready) {
          _close(UpdateDownloadDialogAction.later);
        } else {
          _close(UpdateDownloadDialogAction.cancelled);
        }
      },
      child: GlassDialog(
        title: title,
        message: message,
        content: content,
        actions: actions,
        maxWidth: 360,
      ),
    );
  }

  Widget _buildProgress(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final subtleColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.62)
        : const Color(0xFF6C6C70);
    final progress = _latestProgress;
    final fraction = progress?.fraction;
    final received = progress?.receivedBytes ?? 0;
    final total = progress?.totalBytes ?? widget.asset.sizeBytes;
    final speedLabel = progress == null
        ? ''
        : formatDownloadSpeed(progress.bytesPerSecond);
    final verifying = progress?.verifying ?? false;

    final statusLine = verifying
        ? 'Verifying download…'
        : total > 0
        ? '${formatBytes(received)} of ${formatBytes(total)}'
        : '${formatBytes(received)} downloaded';

    return SizedBox(
      width: 300,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                verifying ? '100%' : '${progress?.percent ?? 0}%',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: textColor,
                ),
              ),
              const Spacer(),
              if (speedLabel.isNotEmpty && !verifying)
                Text(
                  speedLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: subtleColor,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: verifying ? 1 : fraction,
              minHeight: 8,
              backgroundColor: subtleColor.withValues(alpha: 0.18),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFFFF2D55),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  statusLine,
                  style: TextStyle(fontSize: 12.5, color: subtleColor),
                ),
              ),
              if (progress != null && progress.attempt > 1)
                Text(
                  'Attempt ${progress.attempt} of $kUpdateDownloadMaxAttempts',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: subtleColor,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
