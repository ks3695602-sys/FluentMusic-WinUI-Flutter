/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:flutter/foundation.dart';
import 'package:musify/constants/version.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Runtime app metadata backed by [PackageInfo].
///
/// Falls back to the compile-time constants in `constants/version.dart` when
/// the platform channel is unavailable (unit tests, early boot, or platforms
/// where the plugin is not registered).
class AppInfo {
  AppInfo._();

  static String _version = appVersion;
  static String _buildNumber = appBuildNumber;
  static Future<void>? _loading;

  /// Version name, e.g. `1.5.7`.
  static String get version => _version;

  /// Build number, e.g. `21`.
  static String get buildNumber => _buildNumber;

  /// Display label with a leading `v`, e.g. `v1.5.7`.
  static String get versionLabel => 'v$version';

  /// Display label including the build number, e.g. `v1.5.7 (21)`.
  static String get versionWithBuild => 'v$version ($buildNumber)';

  /// Pubspec-style version label, e.g. `1.5.7+21`.
  static String get buildLabel => '$version+$buildNumber';

  /// Loads platform package info once. Safe to call repeatedly.
  static Future<void> load({bool force = false}) {
    if (!force) {
      return _loading ??= _load();
    }
    return _load();
  }

  static Future<void> _load() async {
    try {
      final info = await PackageInfo.fromPlatform().timeout(
        const Duration(seconds: 2),
      );
      final version = info.version.trim();
      final build = info.buildNumber.trim();
      if (version.isNotEmpty) _version = version;
      if (build.isNotEmpty) _buildNumber = build;
    } catch (error) {
      debugPrint('[AppInfo] Using build-time version fallback: $error');
    }
  }

  /// Restores compile-time fallbacks between tests.
  @visibleForTesting
  static void resetForTesting() {
    _version = appVersion;
    _buildNumber = appBuildNumber;
    _loading = null;
  }
}
