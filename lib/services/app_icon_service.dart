/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     FluentMusic is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 */

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// One selectable home-screen icon, mirroring the Windows FluentMusic styles.
@immutable
class AppIconStyle {
  const AppIconStyle({
    required this.id,
    required this.name,
    required this.assetPath,
  });

  /// The id shared with Windows and the Android activity-alias resources.
  final String id;

  /// Name shown in Settings.
  final String name;

  /// Bundled 256 px preview used by the in-app picker.
  final String assetPath;

  /// Default (Liquid Glass), matching Windows `AppIcons.DefaultId`.
  static const defaultId = 'default-liquid';

  /// Resolves any stored id, falling back to [defaultId] for unknown values.
  static AppIconStyle resolve(String? id) {
    for (final style in appIconStyles) {
      if (style.id == id) return style;
    }
    return appIconStyles.firstWhere((style) => style.id == defaultId);
  }
}

/// Every icon style, in the order the Windows Settings pickers list them.
const appIconStyles = <AppIconStyle>[
  AppIconStyle(
    id: 'default-flat',
    name: 'Default (Flat)',
    assetPath: 'assets/images/app_icons/default-flat.png',
  ),
  AppIconStyle(
    id: 'default-liquid',
    name: 'Default (Liquid Glass)',
    assetPath: 'assets/images/app_icons/default-liquid.png',
  ),
  AppIconStyle(
    id: 'default-dark',
    name: 'Default Dark',
    assetPath: 'assets/images/app_icons/default-dark.png',
  ),
  AppIconStyle(
    id: 'dark-graphite',
    name: 'Default Dark (Flat)',
    assetPath: 'assets/images/app_icons/dark-graphite.png',
  ),
  AppIconStyle(
    id: 'liquid-glass-dark',
    name: 'Liquid Glass Dark',
    assetPath: 'assets/images/app_icons/liquid-glass-dark.png',
  ),
  AppIconStyle(
    id: 'liquid-glass-orb',
    name: 'Liquid Glass Orb',
    assetPath: 'assets/images/app_icons/liquid-glass-orb.png',
  ),
  AppIconStyle(
    id: 'dark-round',
    name: 'Dark Round',
    assetPath: 'assets/images/app_icons/dark-round.png',
  ),
  AppIconStyle(
    id: 'clear-glass',
    name: 'Clear Glass',
    assetPath: 'assets/images/app_icons/clear-glass.png',
  ),
  AppIconStyle(
    id: 'monochrome',
    name: 'Monochrome',
    assetPath: 'assets/images/app_icons/monochrome.png',
  ),
  AppIconStyle(
    id: 'tinted-purple',
    name: 'Tinted Purple',
    assetPath: 'assets/images/app_icons/tinted-purple.png',
  ),
  AppIconStyle(
    id: 'tinted-amber',
    name: 'Tinted Amber',
    assetPath: 'assets/images/app_icons/tinted-amber.png',
  ),
  AppIconStyle(
    id: 'tinted-green',
    name: 'Tinted Green',
    assetPath: 'assets/images/app_icons/tinted-green.png',
  ),
  AppIconStyle(
    id: 'tinted-blue',
    name: 'Tinted Blue',
    assetPath: 'assets/images/app_icons/tinted-blue.png',
  ),
  AppIconStyle(
    id: 'neon-purple',
    name: 'Neon Purple',
    assetPath: 'assets/images/app_icons/neon-purple.png',
  ),
  AppIconStyle(
    id: 'neon-red',
    name: 'Neon Red',
    assetPath: 'assets/images/app_icons/neon-red.png',
  ),
  AppIconStyle(
    id: 'neon-green',
    name: 'Neon Green',
    assetPath: 'assets/images/app_icons/neon-green.png',
  ),
  AppIconStyle(
    id: 'neon-amber',
    name: 'Neon Amber',
    assetPath: 'assets/images/app_icons/neon-amber.png',
  ),
  AppIconStyle(
    id: 'neon-cyan',
    name: 'Neon Cyan',
    assetPath: 'assets/images/app_icons/neon-cyan.png',
  ),
];

const _iconStyleKey = 'appIconStyle';

String _storedAppIconStyle() {
  try {
    if (!Hive.isBoxOpen('settings')) return AppIconStyle.defaultId;
    final stored = Hive.box('settings').get(_iconStyleKey);
    return AppIconStyle.resolve(stored is String ? stored : null).id;
  } catch (_) {
    return AppIconStyle.defaultId;
  }
}

/// The icon style the user last applied, kept in sync with the launcher alias.
final ValueNotifier<String> appIconStyleSetting = ValueNotifier<String>(
  _storedAppIconStyle(),
);

/// Switches the Android home-screen icon through activity aliases.
///
/// The native side only exists on Android; every other platform reports
/// unsupported and the Settings entry stays hidden.
class AppIconService {
  AppIconService._();

  static const MethodChannel _channel = MethodChannel(
    'com.fluentmusic.app/app_icon',
  );

  static bool get isPlatformSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Applies [styleId] to the launcher and persists the choice.
  ///
  /// Returns false when the platform cannot switch icons or the native call
  /// fails, leaving the stored preference untouched.
  static Future<bool> applyIconStyle(
    String styleId, {
    MethodChannel channel = _channel,
    bool? platformSupported,
  }) async {
    final style = AppIconStyle.resolve(styleId);
    final supported = platformSupported ?? isPlatformSupported;
    if (!supported) return false;

    bool? applied;
    try {
      applied = await channel.invokeMethod<bool>('setIconStyle', {
        'style': style.id,
      });
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
    if (applied != true) return false;

    appIconStyleSetting.value = style.id;
    if (Hive.isBoxOpen('settings')) {
      await Hive.box('settings').put(_iconStyleKey, style.id);
    }
    return true;
  }

  /// Reads the alias the launcher currently exposes and syncs the setting.
  static Future<String> syncFromPlatform({
    MethodChannel channel = _channel,
    bool? platformSupported,
  }) async {
    final supported = platformSupported ?? isPlatformSupported;
    if (!supported) return appIconStyleSetting.value;

    try {
      final raw = await channel.invokeMethod<String>('getIconStyle');
      final style = AppIconStyle.resolve(raw);
      appIconStyleSetting.value = style.id;
      if (Hive.isBoxOpen('settings')) {
        final stored = Hive.box('settings').get(_iconStyleKey);
        if (stored != style.id) {
          await Hive.box('settings').put(_iconStyleKey, style.id);
        }
      }
      return style.id;
    } on PlatformException {
      return appIconStyleSetting.value;
    } on MissingPluginException {
      return appIconStyleSetting.value;
    }
  }
}
