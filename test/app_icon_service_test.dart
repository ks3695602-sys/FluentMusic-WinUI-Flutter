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
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:musify/services/app_icon_service.dart';

const _expectedIds = <String>{
  'clear-glass',
  'dark-graphite',
  'dark-round',
  'default-dark',
  'default-flat',
  'default-liquid',
  'liquid-glass-dark',
  'liquid-glass-orb',
  'monochrome',
  'neon-amber',
  'neon-cyan',
  'neon-green',
  'neon-purple',
  'neon-red',
  'tinted-amber',
  'tinted-blue',
  'tinted-green',
  'tinted-purple',
};

String _resourceName(String id) => id.replaceAll('-', '_');

String _aliasName(String id) =>
    'com.fluentmusic.app.icons.Icon${id.split('-').map((part) => part[0].toUpperCase() + part.substring(1)).join()}';

({int width, int height}) _pngSize(File file) {
  final bytes = file.readAsBytesSync();
  expect(bytes.length, greaterThan(24), reason: '${file.path} is too small');
  int readInt(int offset) =>
      (bytes[offset] << 24) |
      (bytes[offset + 1] << 16) |
      (bytes[offset + 2] << 8) |
      bytes[offset + 3];
  return (width: readInt(16), height: readInt(20));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppIconStyle catalogue', () {
    test('mirrors the 18 Windows icon style ids', () {
      expect(appIconStyles.length, 18);
      expect(appIconStyles.map((style) => style.id).toSet(), _expectedIds);
      expect(AppIconStyle.resolve(null).id, AppIconStyle.defaultId);
      expect(AppIconStyle.resolve('does-not-exist').id, 'default-liquid');
      for (final style in appIconStyles) {
        expect(AppIconStyle.resolve(style.id).id, style.id);
        expect(style.name.trim(), isNotEmpty);
        expect(style.assetPath, 'assets/images/app_icons/${style.id}.png');
      }
    });

    test('bundles every preview asset and Android launcher resource', () {
      const densities = <String, ({int legacy, int adaptive})>{
        'mdpi': (legacy: 48, adaptive: 108),
        'hdpi': (legacy: 72, adaptive: 162),
        'xhdpi': (legacy: 96, adaptive: 216),
        'xxhdpi': (legacy: 144, adaptive: 324),
        'xxxhdpi': (legacy: 192, adaptive: 432),
      };
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      final colors = File('android/app/src/main/res/values/app_icon_colors.xml')
          .readAsStringSync();
      final mainActivity = File(
        'android/app/src/main/kotlin/com/fluentmusic/app/MainActivity.kt',
      ).readAsStringSync();

      expect('<activity-alias'.allMatches(manifest).length, 18);
      expect(
        manifest,
        contains('android:name="com.fluentmusic.app.MainActivity"'),
      );
      expect(mainActivity, contains('com.fluentmusic.app/app_icon'));

      for (final style in appIconStyles) {
        final res = _resourceName(style.id);
        final alias = _aliasName(style.id);

        expect(File(style.assetPath).existsSync(), isTrue, reason: style.id);
        expect(
          manifest,
          contains('android:name="$alias"'),
          reason: 'missing alias for ${style.id}',
        );
        expect(
          manifest,
          contains('android:icon="@mipmap/ic_launcher_$res"'),
          reason: 'missing icon for ${style.id}',
        );
        expect(
          manifest,
          contains('android:targetActivity="com.fluentmusic.app.MainActivity"'),
        );
        expect(
          mainActivity,
          contains('"${style.id}" to "$alias"'),
          reason: 'MainActivity alias map is out of sync for ${style.id}',
        );
        expect(
          colors,
          contains('name="ic_launcher_${res}_background"'),
          reason: 'missing adaptive background colour for ${style.id}',
        );
        final adaptiveXml = File(
          'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_$res.xml',
        );
        expect(adaptiveXml.existsSync(), isTrue, reason: style.id);
        final xml = adaptiveXml.readAsStringSync();
        expect(xml, contains('@color/ic_launcher_${res}_background'));
        expect(xml, contains('@mipmap/ic_launcher_${res}_foreground'));

        for (final entry in densities.entries) {
          final legacy = File(
            'android/app/src/main/res/mipmap-${entry.key}/ic_launcher_$res.png',
          );
          expect(
            legacy.existsSync(),
            isTrue,
            reason: '${style.id} ${entry.key}',
          );
          final legacySize = _pngSize(legacy);
          expect(legacySize.width, entry.value.legacy);
          expect(legacySize.height, entry.value.legacy);

          final foreground = File(
            'android/app/src/main/res/mipmap-${entry.key}/ic_launcher_${res}_foreground.png',
          );
          expect(
            foreground.existsSync(),
            isTrue,
            reason: '${style.id} ${entry.key} foreground',
          );
          final foregroundSize = _pngSize(foreground);
          expect(foregroundSize.width, entry.value.adaptive);
          expect(foregroundSize.height, entry.value.adaptive);
        }
      }
    });
  });

  group('AppIconService channel', () {
    const channel = MethodChannel('test/app_icon');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      appIconStyleSetting.value = AppIconStyle.defaultId;
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('applies a style through the native channel', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });

      final applied = await AppIconService.applyIconStyle(
        'neon-cyan',
        channel: channel,
        platformSupported: true,
      );

      expect(applied, isTrue);
      expect(calls.single.method, 'setIconStyle');
      expect(calls.single.arguments, {'style': 'neon-cyan'});
      expect(appIconStyleSetting.value, 'neon-cyan');
    });

    test('normalizes unknown ids to the default style', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });

      await AppIconService.applyIconStyle(
        'unknown-style',
        channel: channel,
        platformSupported: true,
      );

      expect(calls.single.arguments, {'style': 'default-liquid'});
      expect(appIconStyleSetting.value, 'default-liquid');
    });

    test('does nothing on unsupported platforms', () async {
      var called = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        called = true;
        return true;
      });

      final applied = await AppIconService.applyIconStyle(
        'neon-red',
        channel: channel,
        platformSupported: false,
      );

      expect(applied, isFalse);
      expect(called, isFalse);
      expect(appIconStyleSetting.value, 'default-liquid');
    });

    test('keeps the preference when the native call fails', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => false);

      final applied = await AppIconService.applyIconStyle(
        'tinted-green',
        channel: channel,
        platformSupported: true,
      );

      expect(applied, isFalse);
      expect(appIconStyleSetting.value, 'default-liquid');
    });

    test('survives a PlatformException from the launcher', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'denied');
      });

      final applied = await AppIconService.applyIconStyle(
        'tinted-blue',
        channel: channel,
        platformSupported: true,
      );

      expect(applied, isFalse);
      expect(appIconStyleSetting.value, 'default-liquid');
    });

    test('falls back when no native handler is registered', () async {
      const unmocked = MethodChannel('test/app_icon_unmocked');

      final applied = await AppIconService.applyIconStyle(
        'neon-green',
        channel: unmocked,
        platformSupported: true,
      );

      expect(applied, isFalse);
      expect(appIconStyleSetting.value, 'default-liquid');
    });

    test('syncs the selected style from the launcher', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getIconStyle');
        return 'tinted-purple';
      });

      final style = await AppIconService.syncFromPlatform(
        channel: channel,
        platformSupported: true,
      );

      expect(style, 'tinted-purple');
      expect(appIconStyleSetting.value, 'tinted-purple');
    });

    test('sync keeps the current style when the native call fails', () async {
      appIconStyleSetting.value = 'clear-glass';
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'unavailable');
      });

      final style = await AppIconService.syncFromPlatform(
        channel: channel,
        platformSupported: true,
      );

      expect(style, 'clear-glass');
      expect(appIconStyleSetting.value, 'clear-glass');
    });
  });

  group('AppIconService persistence', () {
    const channel = MethodChannel('test/app_icon_persist');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Directory tempDir;

    setUpAll(() async {
      tempDir = await Directory.systemTemp.createTemp('fluent_icon_test');
      Hive.init(tempDir.path);
      await Hive.openBox('settings');
    });

    setUp(() async {
      await Hive.box('settings').clear();
      appIconStyleSetting.value = AppIconStyle.defaultId;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getIconStyle') return 'neon-amber';
        return true;
      });
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    tearDownAll(() async {
      await Hive.close();
      try {
        await tempDir.delete(recursive: true);
      } on FileSystemException {
        // Windows can hold the box lock for a moment after close.
      }
    });

    test('applyIconStyle stores the chosen style in settings', () async {
      final applied = await AppIconService.applyIconStyle(
        'neon-red',
        channel: channel,
        platformSupported: true,
      );

      expect(applied, isTrue);
      expect(Hive.box('settings').get('appIconStyle'), 'neon-red');
      expect(appIconStyleSetting.value, 'neon-red');
    });

    test(
      'syncFromPlatform stores the launcher style when it differs',
      () async {
        await Hive.box('settings').put('appIconStyle', 'default-liquid');

        await AppIconService.syncFromPlatform(
          channel: channel,
          platformSupported: true,
        );

        expect(Hive.box('settings').get('appIconStyle'), 'neon-amber');
        expect(appIconStyleSetting.value, 'neon-amber');
      },
    );

    test('failed apply does not overwrite the stored style', () async {
      await Hive.box('settings').put('appIconStyle', 'monochrome');
      messenger.setMockMethodCallHandler(channel, (call) async => false);

      final applied = await AppIconService.applyIconStyle(
        'dark-round',
        channel: channel,
        platformSupported: true,
      );

      expect(applied, isFalse);
      expect(Hive.box('settings').get('appIconStyle'), 'monochrome');
    });
  });
}
