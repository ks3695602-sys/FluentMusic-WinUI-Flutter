/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart'
    show
        Colors,
        FilledButton,
        ListTile,
        RoundedRectangleBorder,
        Theme,
        ThemeMode,
        showModalBottomSheet;
import 'package:musify/main.dart' show Musify;
import 'package:musify/screens/settings/account_page.dart';
import 'package:musify/screens/settings/settings_subpages.dart'
    show buildSubpageBackground;
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/onboarding/welcome_state.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/updates/update_service.dart';
import 'package:musify/utilities/language_utils.dart';

/// Calm first-run setup: local-first welcome, appearance, language, update
/// preferences and an optional account link. Existing installs never see it.
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  late String _languageCode;
  late int _themeIndex;
  late String _glassQuality;
  late bool _autoUpdates;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final settings = Hive.box('settings');
    _languageCode =
        settings.get('languageCode', defaultValue: 'en') as String? ?? 'en';
    _themeIndex =
        (settings.get('themeIndex', defaultValue: 0) as num?)?.toInt() ?? 0;
    _glassQuality = liquidGlassQualitySetting.value;
    _autoUpdates = UpdateService.instance.autoChecksEnabled;
  }

  void _setTheme(int index) {
    setState(() => _themeIndex = index);
    final mode = index == 0
        ? ThemeMode.system
        : (index == 1 ? ThemeMode.light : ThemeMode.dark);
    addOrUpdateData<int>('settings', 'themeIndex', mode.index);
    Musify.updateAppState(context, newThemeMode: mode);
  }

  void _setGlassQuality(String quality) {
    setState(() => _glassQuality = quality);
    setLiquidGlassQuality(quality);
  }

  Future<void> _chooseLanguage() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final codes = appLanguages.toList()..sort();
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: isDark ? const Color(0xFF1C1C1E) : Colors.white,
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              for (final code in codes)
                ListTile(
                  title: Text(
                    getLanguageDisplayName(sheetContext, code),
                    style: TextStyle(
                      color: isDark ? Colors.white : const Color(0xFF1C1C1E),
                      fontWeight: code == _languageCode
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                  trailing: code == _languageCode
                      ? const Icon(CupertinoIcons.checkmark_alt, size: 20)
                      : Text(
                          code.toUpperCase(),
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? Colors.white60
                                : const Color(0xFF636366),
                          ),
                        ),
                  onTap: () => Navigator.of(sheetContext).pop(code),
                ),
            ],
          ),
        );
      },
    );
    if (!mounted || selected == null || selected == _languageCode) return;
    setState(() => _languageCode = selected);
    await addOrUpdateData<String>('settings', 'languageCode', selected);
    if (!mounted) return;
    await Musify.updateAppState(
      context,
      newLocale: getLocaleFromLanguageCode(selected),
    );
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final settings = Hive.box('settings');
      await settings.put('themeIndex', _themeIndex);
      await settings.put('languageCode', _languageCode);
      await UpdateService.instance.setAutoChecksEnabled(_autoUpdates);
      setLiquidGlassQuality(_glassQuality);
      await settings.put(kWelcomeCompletedKey, true);
      await settings.put(kWelcomeVersionKey, kWelcomeVersion);
      NavigationManager.endWelcomeReplay();
      if (!mounted) return;
      context.go(NavigationManager.homePath);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark ? Colors.white70 : const Color(0xFF636366);
    final themeModeValue = _themeIndex == 0
        ? ThemeMode.system
        : (_themeIndex == 1 ? ThemeMode.light : ThemeMode.dark);
    final glassIndex = switch (_glassQuality) {
      'minimal' => 2,
      'standard' => 1,
      _ => 0,
    };

    return GlassScaffold(
      extendBody: false,
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      body: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 28),
          children: [
            Center(
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: const Color(0xFFFA2D48).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: const Icon(
                  CupertinoIcons.music_note,
                  size: 36,
                  color: Color(0xFFFA2D48),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Welcome to FluentMusic',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your music, your library, local first. Pick a few defaults now '
              '— you can change all of them later in Settings.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.4, color: subtitleColor),
            ),
            const SizedBox(height: 22),
            GlassGroupedSection(
              surfaceStyle: GlassSurfaceStyle.solid,
              header: Text(
                'APPEARANCE',
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              children: [
                GlassListTile(
                  leading: const Icon(
                    CupertinoIcons.sun_max_fill,
                    color: Color(0xFFFFCC00),
                  ),
                  title: Text('Theme', style: TextStyle(color: titleColor)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: GlassSegmentedControl(
                      segments: const [
                        GlassSegment(label: 'System'),
                        GlassSegment(label: 'Light'),
                        GlassSegment(label: 'Dark'),
                      ],
                      selectedTextStyle: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF1C1C1E),
                        fontWeight: FontWeight.w600,
                      ),
                      unselectedTextStyle: TextStyle(
                        color: isDark
                            ? Colors.white70
                            : const Color(0xFF3C3C43),
                      ),
                      selectedIndex: themeModeValue.index,
                      onSegmentSelected: _setTheme,
                    ),
                  ),
                ),
                GlassListTile(
                  leading: const Icon(
                    CupertinoIcons.sparkles,
                    color: Color(0xFF5E5CE6),
                  ),
                  title: Text(
                    'Glass quality',
                    style: TextStyle(color: titleColor),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: GlassSegmentedControl(
                      segments: const [
                        GlassSegment(label: 'Premium'),
                        GlassSegment(label: 'Standard'),
                        GlassSegment(label: 'Minimal'),
                      ],
                      selectedTextStyle: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF1C1C1E),
                        fontWeight: FontWeight.w600,
                      ),
                      unselectedTextStyle: TextStyle(
                        color: isDark
                            ? Colors.white70
                            : const Color(0xFF3C3C43),
                      ),
                      selectedIndex: glassIndex,
                      onSegmentSelected: (index) {
                        _setGlassQuality(
                          index == 0
                              ? 'premium'
                              : (index == 1 ? 'standard' : 'minimal'),
                        );
                      },
                    ),
                  ),
                ),
                GlassListTile(
                  leading: const Icon(
                    CupertinoIcons.globe,
                    color: Color(0xFF007AFF),
                  ),
                  title: Text('Language', style: TextStyle(color: titleColor)),
                  subtitle: Text(
                    '${getLanguageDisplayName(context, _languageCode)}'
                    ' · ${_languageCode.toUpperCase()}',
                    style: TextStyle(color: subtitleColor, fontSize: 12),
                  ),
                  trailing: GlassListTile.chevron,
                  onTap: _chooseLanguage,
                ),
              ],
            ),
            const SizedBox(height: 18),
            GlassGroupedSection(
              surfaceStyle: GlassSurfaceStyle.solid,
              header: Text(
                'UPDATES',
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              children: [
                GlassListTile(
                  leading: const Icon(
                    CupertinoIcons.arrow_down_circle_fill,
                    color: Color(0xFFFF2D55),
                  ),
                  title: Text(
                    'Automatic update checks',
                    style: TextStyle(color: titleColor),
                  ),
                  subtitle: Text(
                    'Check GitHub Releases every 2 minutes while the app is '
                    'open and online',
                    style: TextStyle(color: subtitleColor, fontSize: 12),
                  ),
                  trailing: CupertinoSwitch(
                    value: _autoUpdates,
                    activeTrackColor: const Color(0xFFFF2D55),
                    onChanged: (value) => setState(() => _autoUpdates = value),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            GlassGroupedSection(
              surfaceStyle: GlassSurfaceStyle.solid,
              header: Text(
                'ACCOUNT',
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              children: [
                GlassListTile(
                  leading: const Icon(
                    CupertinoIcons.person_crop_circle_fill,
                    color: Color(0xFF34C759),
                  ),
                  title: Text(
                    'Continue offline by default',
                    style: TextStyle(color: titleColor),
                  ),
                  subtitle: Text(
                    'No account is needed. Signing in is optional and only '
                    'enables cloud sync of your library.',
                    style: TextStyle(color: subtitleColor, fontSize: 12),
                  ),
                  trailing: GlassListTile.chevron,
                  onTap: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => const AccountSettingsPage(),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 22),
            SizedBox(
              height: 54,
              child: FilledButton(
                onPressed: _saving ? null : _finish,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFA2D48),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: _saving
                    ? const CupertinoActivityIndicator()
                    : const Text(
                        'Get started',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Everything stays on this device unless you choose to sign in.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: subtitleColor.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
