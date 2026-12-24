/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

import 'package:musify/services/updates/update_models.dart';
import 'package:musify/utilities/platform_utils.dart';

/// Native Android bridge for update storage, install permission and APK
/// installation. Implemented in `MainActivity.kt`.
const MethodChannel appUpdateChannel = MethodChannel(
  'com.fluentmusic.app/app_update',
);

enum UpdateInstallOutcome { launched, permissionRequired, unavailable, failed }

class UpdateInstallResult {
  const UpdateInstallResult(this.outcome, {this.message});

  final UpdateInstallOutcome outcome;
  final String? message;

  bool get launched => outcome == UpdateInstallOutcome.launched;
}

/// Coordinates with Android's package installer.
///
/// Downloads stay inside the app's private `filesDir/updates` directory and
/// are exposed to the installer through a `FileProvider` content URI, so the
/// app never needs broad storage permissions.
class UpdateInstaller {
  UpdateInstaller._();

  static final UpdateInstaller instance = UpdateInstaller._();

  static const String _keyPendingVersion = 'update_pending_install_version';
  static const String _keyPendingPath = 'update_pending_install_path';
  static const String _keyPendingAt = 'update_pending_install_at';

  /// How long a tapped Install keeps waiting for the permission screen.
  static const Duration pendingInstallWindow = Duration(minutes: 5);

  Box<dynamic>? get _box =>
      Hive.isBoxOpen('settings') ? Hive.box('settings') : null;

  static bool get isSupported => isAndroidPlatform;

  /// App-private directory for update APKs, or `null` when unavailable.
  Future<String?> updateDirectory() async {
    if (!isSupported) return null;
    try {
      return await appUpdateChannel.invokeMethod<String>('getUpdateDirectory');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> canInstallPackages() async {
    if (!isSupported) return false;
    try {
      return await appUpdateChannel.invokeMethod<bool>('canInstallPackages') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openInstallPermissionSettings() async {
    if (!isSupported) return false;
    try {
      return await appUpdateChannel.invokeMethod<bool>(
            'openInstallPermissionSettings',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens Android's package installer for [update].
  ///
  /// When the "install unknown apps" permission is missing, the system
  /// permission screen is opened and the update is remembered briefly so the
  /// installer can continue automatically when the user returns.
  Future<UpdateInstallResult> install(
    DownloadedUpdate update, {
    bool rememberPendingPermission = true,
  }) async {
    if (!isSupported) {
      return const UpdateInstallResult(UpdateInstallOutcome.unavailable);
    }
    final file = File(update.path);
    if (!file.existsSync() || file.lengthSync() <= 0) {
      return const UpdateInstallResult(
        UpdateInstallOutcome.failed,
        message: 'The downloaded update file is missing. Download it again.',
      );
    }

    if (!await canInstallPackages()) {
      return _requestInstallPermission(
        update,
        rememberPendingPermission: rememberPendingPermission,
      );
    }

    try {
      final launched =
          await appUpdateChannel.invokeMethod<bool>('installApk', {
            'path': update.path,
          }) ??
          false;
      if (!launched) {
        return const UpdateInstallResult(
          UpdateInstallOutcome.failed,
          message: 'Android could not open the installer.',
        );
      }
      return const UpdateInstallResult(UpdateInstallOutcome.launched);
    } on MissingPluginException {
      return const UpdateInstallResult(
        UpdateInstallOutcome.unavailable,
        message: 'In-app install is not available on this build.',
      );
    } on PlatformException catch (error) {
      if (error.code == 'permission_required') {
        return _requestInstallPermission(
          update,
          rememberPendingPermission: rememberPendingPermission,
        );
      }
      return UpdateInstallResult(
        UpdateInstallOutcome.failed,
        message: error.message ?? 'Android could not open the installer.',
      );
    }
  }

  Future<UpdateInstallResult> _requestInstallPermission(
    DownloadedUpdate update, {
    required bool rememberPendingPermission,
  }) async {
    if (rememberPendingPermission) {
      final box = _box;
      if (box != null) {
        await box.put(_keyPendingVersion, update.version);
        await box.put(_keyPendingPath, update.path);
        await box.put(_keyPendingAt, DateTime.now().toIso8601String());
      }
    }
    final opened = await openInstallPermissionSettings();
    return UpdateInstallResult(
      UpdateInstallOutcome.permissionRequired,
      message: opened
          ? 'Allow FluentMusic to install unknown apps, then come back to finish the update.'
          : 'Could not open Android install settings.',
    );
  }

  /// Continues an install that was paused to grant the install permission.
  ///
  /// Returns `null` when there is nothing pending, the pending window expired,
  /// or permission still is not granted.
  Future<UpdateInstallResult?> resumePendingInstall() async {
    if (!isSupported) return null;
    final box = _box;
    if (box == null) return null;
    final version = box.get(_keyPendingVersion)?.toString();
    final path = box.get(_keyPendingPath)?.toString();
    final at = DateTime.tryParse(box.get(_keyPendingAt)?.toString() ?? '');
    if (version == null || version.isEmpty || path == null || path.isEmpty) {
      return null;
    }
    await clearPendingInstall();

    if (at == null) return null;
    final age = DateTime.now().difference(at);
    if (age.isNegative || age > pendingInstallWindow) return null;
    if (!await canInstallPackages()) return null;
    final file = File(path);
    if (!file.existsSync()) return null;
    final update = DownloadedUpdate(
      version: version,
      path: path,
      sizeBytes: file.lengthSync(),
      downloadedAt: at,
    );
    return install(update, rememberPendingPermission: false);
  }

  Future<void> clearPendingInstall() async {
    final box = _box;
    if (box == null) return;
    await box.delete(_keyPendingVersion);
    await box.delete(_keyPendingPath);
    await box.delete(_keyPendingAt);
  }
}
