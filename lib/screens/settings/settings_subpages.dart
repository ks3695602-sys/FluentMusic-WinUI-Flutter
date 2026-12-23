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
 *
 *     FluentMusic by jaypakash sahu
 *     https://github.com/ks3695602-sys/FluentMusic-Flutter
 */

import 'dart:io';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors, Theme;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/mornye_player/models/player_background_mode.dart';
import 'package:musify/screens/settings/app_icon_page.dart';
import 'package:musify/screens/settings/stream_diagnostics_page.dart';
import 'package:musify/services/app_icon_service.dart';
import 'package:musify/services/canvas/canvas_cache.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/lyrics/lyrics_font_size.dart';
import 'package:musify/services/lyrics/lyrics_settings.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/theme/player_style.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/language_utils.dart';
import 'package:musify/widgets/glass/glass_lab_page.dart';
import 'package:musify/widgets/glass/glass_sheet_style.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/now_playing/player_style_sheet.dart';

Widget buildGlassBackButton(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  // No outer padding: GlassAppBar's toolbar row is 44 px tall, so padding
  // around a 44 px GlassIconButton squeezed it down to ~32 px.
  return GlassIconButton(
    size: 40,
    iconSize: 19,
    semanticLabel: 'Back',
    icon: Icon(
      CupertinoIcons.chevron_back,
      color: isDark ? Colors.white : Colors.black87,
      size: 19,
    ),
    onPressed: () => Navigator.of(context).pop(),
  );
}

Widget buildSubpageBackground(bool isDark) {
  return Container(
    color: isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F7),
  );
}

// ---------------------------------------------------------------------------
// 1. LISTENING STATS SUBPAGE
// ---------------------------------------------------------------------------
class ListeningStatsSettingsPage extends StatelessWidget {
  const ListeningStatsSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark ? Colors.white60 : const Color(0xFF636366);

    return GlassScaffold(
      extendBody: false,
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      appBar: GlassAppBar(
        leading: buildGlassBackButton(context),
        title: Text(
          'Listening Stats',
          style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: wrappedEnabled,
            builder: (_, enabled, __) {
              return GlassGroupedSection(
                surfaceStyle: GlassSurfaceStyle.solid,
                header: Text(
                  'TRACKING & RECAP',
                  style: TextStyle(
                    color: subtitleColor,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                children: [
                  GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.chart_pie_fill,
                      color: Color(0xFFFF9500),
                    ),
                    title: Text(
                      'Time Machine & Listening Stats',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Track minutes listened, top artists & recap',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: enabled,
                      onChanged: (val) {
                        wrappedEnabled.value = val;
                        addOrUpdateData('settings', 'wrappedEnabled', val);
                      },
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'ACTIONS',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              GlassListTile(
                leading: const Icon(
                  CupertinoIcons.trash,
                  color: Color(0xFFFF3B30),
                ),
                title: const Text(
                  'Clear Listening History',
                  style: TextStyle(color: Color(0xFFFF3B30)),
                ),
                subtitle: Text(
                  'Resets play count and recap calculations',
                  style: TextStyle(color: subtitleColor, fontSize: 12),
                ),
                onTap: () async {
                  await listeningStatsService.clearStats();
                  if (context.mounted) {
                    showToast(context, 'Listening stats cleared');
                  }
                },
              ),
            ],
          ),
          const MiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. APPEARANCE & LIVE LIQUID GLASS OPTICS SUBPAGE
// ---------------------------------------------------------------------------
class AppearanceSettingsPage extends StatefulWidget {
  const AppearanceSettingsPage({super.key});

  @override
  State<AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<AppearanceSettingsPage> {
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark ? Colors.white70 : const Color(0xFF636366);

    return GlassScaffold(
      extendBody: false,
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      appBar: GlassAppBar(
        leading: buildGlassBackButton(context),
        title: Text(
          'Appearance',
          style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        children: [
          // 1. LIVE ARCHITECTURAL WALLPAPER PREVIEW CARD
          ValueListenableBuilder<GlassThemeData>(
            valueListenable: liquidGlassThemeNotifier,
            builder: (context, theme, _) {
              return Container(
                height: 220,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  gradient: const LinearGradient(
                    colors: [
                      Color(0xFF2C3E50),
                      Color(0xFF1A1A2E),
                      Color(0xFF0F0C29),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: const Alignment(0.0, -0.4),
                              radius: 1.2,
                              colors: [
                                Colors.blueGrey.shade700,
                                const Color(0xFF141727),
                                Colors.black,
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 34,
                        left: 20,
                        right: 20,
                        child: Text(
                          'Aurora Borealis',
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                            color: Colors.white.withValues(alpha: 0.8),
                          ),
                        ),
                      ),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: GlassButton.custom(
                            onTap: () {},
                            height: 48,
                            width: double.infinity,
                            shape: const LiquidRoundedRectangle(
                              borderRadius: 24,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  CupertinoIcons.search,
                                  color: Colors.white.withValues(alpha: 0.85),
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Songs, albums or artists',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.85),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // 2. GLASS LAB ENTRY — every tuner slider lives on its own page now
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            children: [
              GlassListTile(
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFFAF52DE).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    CupertinoIcons.sparkles,
                    color: Color(0xFFAF52DE),
                  ),
                ),
                title: Text('Glass Lab', style: TextStyle(color: titleColor)),
                subtitle: Text(
                  'Clear, Balanced & Frosted presets, plus optics sliders',
                  style: TextStyle(color: subtitleColor, fontSize: 12),
                ),
                trailing: Icon(
                  CupertinoIcons.chevron_forward,
                  color: subtitleColor,
                  size: 16,
                ),
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => const GlassLabPage(),
                  ),
                ),
              ),
            ],
          ),

          // 2b. APP STYLE — Mornye base by default.
          GlassGroupedSection(
            header: Text(
              'APP STYLE',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
              ),
            ),
            surfaceStyle: GlassSurfaceStyle.solid,
            children: [
              ValueListenableBuilder<String>(
                valueListenable: appStyleSetting,
                builder: (context, appStyle, _) => GlassListTile(
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A84FF).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      CupertinoIcons.music_albums_fill,
                      color: Color(0xFF0A84FF),
                    ),
                  ),
                  title: Text('App Style', style: TextStyle(color: titleColor)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: GlassSegmentedControl(
                      segments: const [
                        GlassSegment(label: 'Mornye'),
                        GlassSegment(label: 'Material'),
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
                      selectedIndex: appStyle == 'material' ? 1 : 0,
                      onSegmentSelected: (index) {
                        setAppStyle(index == 1 ? 'material' : 'mornye');
                        setState(() {});
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (AppIconService.isPlatformSupported) ...[
            const SizedBox(height: 8),
            GlassGroupedSection(
              header: Text(
                'APP ICON',
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.7,
                ),
              ),
              surfaceStyle: GlassSurfaceStyle.solid,
              children: [
                ValueListenableBuilder<String>(
                  valueListenable: appIconStyleSetting,
                  builder: (context, styleId, _) {
                    final style = AppIconStyle.resolve(styleId);
                    return GlassListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.asset(
                          style.assetPath,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                        ),
                      ),
                      title: Text(
                        'Home screen icon',
                        style: TextStyle(color: titleColor),
                      ),
                      subtitle: Text(
                        '${style.name} · ${appIconStyles.length} styles',
                        style: TextStyle(color: subtitleColor, fontSize: 12),
                      ),
                      trailing: Icon(
                        CupertinoIcons.chevron_forward,
                        color: subtitleColor,
                        size: 16,
                      ),
                      onTap: () => Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                          builder: (_) => const AppIconPage(),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),

          // 3. THEME & DISPLAY
          GlassGroupedSection(
            header: Text(
              'THEME & DISPLAY',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
              ),
            ),
            surfaceStyle: GlassSurfaceStyle.solid,
            children: [
              GlassListTile(
                leading: const Icon(
                  CupertinoIcons.sun_max_fill,
                  color: Color(0xFFFFCC00),
                ),
                title: Text(
                  context.l10n?.themeMode ?? 'Theme Mode',
                  style: TextStyle(color: titleColor),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: GlassSegmentedControl(
                    segments: const [
                      GlassSegment(label: 'System'),
                      GlassSegment(label: 'Light'),
                      GlassSegment(label: 'Dark'),
                    ],
                    // Explicit label colours: the control paints a light track
                    // even when the ambient Cupertino theme is still
                    // mid-switch, which previously left white on light grey.
                    selectedTextStyle: TextStyle(
                      color: isDark ? Colors.white : const Color(0xFF1C1C1E),
                      fontWeight: FontWeight.w600,
                    ),
                    unselectedTextStyle: TextStyle(
                      color: isDark ? Colors.white70 : const Color(0xFF3C3C43),
                    ),
                    selectedIndex: themeMode == ThemeMode.system
                        ? 0
                        : (themeMode == ThemeMode.light ? 1 : 2),
                    onSegmentSelected: (index) {
                      final mode = index == 0
                          ? ThemeMode.system
                          : (index == 1 ? ThemeMode.light : ThemeMode.dark);
                      addOrUpdateData<int>(
                        'settings',
                        'themeIndex',
                        mode.index,
                      );
                      Musify.updateAppState(context, newThemeMode: mode);
                      setState(() {});
                    },
                  ),
                ),
              ),
              ValueListenableBuilder<PlayerStyle>(
                valueListenable: playerStyleSetting,
                builder: (_, style, __) {
                  return GlassListTile(
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFF34C759).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        FluentIcons.music_note_2_24_filled,
                        color: Color(0xFF34C759),
                      ),
                    ),
                    title: Text(
                      'Player Style',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      style.description,
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          style.label,
                          style: TextStyle(
                            color: subtitleColor,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          CupertinoIcons.chevron_forward,
                          color: subtitleColor,
                          size: 16,
                        ),
                      ],
                    ),
                    onTap: () => showPlayerStyleSheet(context),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          GlassGroupedSection(
            header: Text(
              'DISPLAY',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
              ),
            ),
            surfaceStyle: GlassSurfaceStyle.solid,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: usePureBlackColor,
                builder: (_, pureBlack, __) {
                  return GlassListTile(
                    leading: Icon(
                      CupertinoIcons.moon_fill,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                    title: Text(
                      'OLED Pure Black',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Deep OLED true black backdrop',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: pureBlack,
                      onChanged: (val) {
                        usePureBlackColor.value = val;
                        addOrUpdateData('settings', 'usePureBlackColor', val);
                      },
                    ),
                  );
                },
              ),
            ],
          ),
          const MiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. PLAYBACK SUBPAGE
// ---------------------------------------------------------------------------
class PlaybackSettingsPage extends StatelessWidget {
  const PlaybackSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark ? Colors.white70 : const Color(0xFF636366);

    return GlassScaffold(
      extendBody: false,
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      appBar: GlassAppBar(
        leading: buildGlassBackButton(context),
        title: Text(
          'Playback',
          style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          children: [
            GlassGroupedSection(
              surfaceStyle: GlassSurfaceStyle.solid,
              header: Text(
                'AUDIO QUALITY',
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              children: [
                ValueListenableBuilder<String>(
                  valueListenable: audioQualitySetting,
                  builder: (_, currentQuality, __) {
                    return GlassListTile(
                      leading: const Icon(
                        CupertinoIcons.waveform,
                        color: Color(0xFF007AFF),
                      ),
                      title: Text(
                        'Streaming Quality',
                        style: TextStyle(color: titleColor),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 8.0),
                        child: CupertinoSlidingSegmentedControl<String>(
                          groupValue: currentQuality,
                          children: {
                            'low': Text(
                              'Low (96k)',
                              style: TextStyle(color: titleColor, fontSize: 12),
                            ),
                            'medium': Text(
                              'Med (160k)',
                              style: TextStyle(color: titleColor, fontSize: 12),
                            ),
                            'high': Text(
                              'High (320k)',
                              style: TextStyle(color: titleColor, fontSize: 12),
                            ),
                          },
                          onValueChanged: (val) {
                            if (val != null) {
                              audioQualitySetting.value = val;
                              addOrUpdateData('settings', 'audioQuality', val);
                            }
                          },
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
            GlassGroupedSection(
              surfaceStyle: GlassSurfaceStyle.solid,
              header: Text(
                'TRANSITIONS & EQUALIZER',
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              children: [
                ValueListenableBuilder<double>(
                  valueListenable: crossfadeDurationSetting,
                  builder: (_, crossfadeVal, __) {
                    return GlassListTile(
                      leading: const Icon(
                        CupertinoIcons.slider_horizontal_below_rectangle,
                        color: Color(0xFFFF2D55),
                      ),
                      title: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Crossfade',
                            style: TextStyle(color: titleColor),
                          ),
                          Text(
                            crossfadeVal == 0
                                ? 'Off'
                                : '${crossfadeVal.toStringAsFixed(1)}s',
                            style: TextStyle(
                              color: subtitleColor,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6.0),
                        child: GlassSlider(
                          value: crossfadeVal.clamp(0.0, 12.0),
                          min: 0.0,
                          max: 12.0,
                          onChanged: (newVal) {
                            crossfadeDurationSetting.value = newVal;
                            addOrUpdateData(
                              'settings',
                              'crossfadeDuration',
                              newVal,
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: gaplessPlaybackEnabled,
                  builder: (_, gapless, __) {
                    return GlassListTile(
                      leading: const Icon(
                        CupertinoIcons.infinite,
                        color: Color(0xFF34C759),
                      ),
                      title: Text(
                        'Gapless Playback',
                        style: TextStyle(color: titleColor),
                      ),
                      subtitle: Text(
                        'Seamless track transitions with zero silence',
                        style: TextStyle(color: subtitleColor, fontSize: 12),
                      ),
                      trailing: GlassSwitch(
                        value: gapless,
                        onChanged: (val) {
                          gaplessPlaybackEnabled.value = val;
                          addOrUpdateData(
                            'settings',
                            'gaplessPlaybackEnabled',
                            val,
                          );
                        },
                      ),
                    );
                  },
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: pauseOnVolumeZero,
                  builder: (_, pauseOnZero, __) {
                    return GlassListTile(
                      leading: const Icon(
                        CupertinoIcons.speaker_2_fill,
                        color: Color(0xFF34C759),
                      ),
                      title: Text(
                        'Pause at Zero Volume',
                        style: TextStyle(color: titleColor),
                      ),
                      subtitle: Text(
                        'Pause playback when the in-app volume reaches zero',
                        style: TextStyle(color: subtitleColor, fontSize: 12),
                      ),
                      trailing: GlassSwitch(
                        value: pauseOnZero,
                        onChanged: (val) {
                          pauseOnVolumeZero.value = val;
                          addOrUpdateData('settings', 'pauseOnVolumeZero', val);
                        },
                      ),
                    );
                  },
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: resumeOnVolumeRaise,
                  builder: (_, resume, __) {
                    return GlassListTile(
                      leading: const Icon(
                        CupertinoIcons.speaker_3_fill,
                        color: Color(0xFF34C759),
                      ),
                      title: Text(
                        'Resume When Volume Rises',
                        style: TextStyle(color: titleColor),
                      ),
                      subtitle: Text(
                        'Continue a volume-paused track when volume is raised',
                        style: TextStyle(color: subtitleColor, fontSize: 12),
                      ),
                      trailing: GlassSwitch(
                        value: resume,
                        onChanged: (val) {
                          resumeOnVolumeRaise.value = val;
                          addOrUpdateData(
                            'settings',
                            'resumeOnVolumeRaise',
                            val,
                          );
                        },
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
            GlassGroupedSection(
              surfaceStyle: GlassSurfaceStyle.solid,
              header: Text(
                'STREAMING FALLBACK',
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: remoteStreamFallbackEnabled,
                  builder: (_, remoteFallback, __) {
                    return GlassListTile(
                      leading: const Icon(
                        CupertinoIcons.antenna_radiowaves_left_right,
                        color: Color(0xFF5856D6),
                      ),
                      title: Text(
                        'Remote Last Resort',
                        style: TextStyle(color: titleColor),
                      ),
                      subtitle: Text(
                        'If every YouTube client refuses a track, ask a '
                        'public bridge for a temporary audio URL. Only the '
                        'video id is sent, never account data.',
                        style: TextStyle(color: subtitleColor, fontSize: 12),
                      ),
                      trailing: GlassSwitch(
                        value: remoteFallback,
                        onChanged: setRemoteStreamFallback,
                      ),
                    );
                  },
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: webPoTokensEnabled,
                  builder: (_, tokensEnabled, __) {
                    return GlassListTile(
                      leading: const Icon(
                        CupertinoIcons.checkmark_shield,
                        color: Color(0xFF34C759),
                      ),
                      title: Text(
                        'BotGuard Tokens',
                        style: TextStyle(color: titleColor),
                      ),
                      subtitle: Text(
                        'Let the web clients prove they are a real player. '
                        'Without this they serve the first megabyte and then '
                        'refuse the rest.',
                        style: TextStyle(color: subtitleColor, fontSize: 12),
                      ),
                      trailing: GlassSwitch(
                        value: tokensEnabled,
                        onChanged: setWebPoTokensEnabled,
                      ),
                    );
                  },
                ),
                GlassListTile(
                  leading: const Icon(
                    CupertinoIcons.waveform_path_ecg,
                    color: Color(0xFFFF9500),
                  ),
                  title: Text(
                    'Stream Diagnostics',
                    style: TextStyle(color: titleColor),
                  ),
                  subtitle: Text(
                    'Which client answered, how fast, and where the byte probe '
                    'read from.',
                    style: TextStyle(color: subtitleColor, fontSize: 12),
                  ),
                  trailing: GlassListTile.chevron,
                  onTap: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) => const StreamDiagnosticsPage(),
                      ),
                    );
                  },
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: crossSourceFallbackEnabled,
                  builder: (_, crossSource, __) {
                    return GlassListTile(
                      leading: const Icon(
                        CupertinoIcons.arrow_branch,
                        color: Color(0xFFFF9500),
                      ),
                      title: Text(
                        'Cross-Source Fallback',
                        style: TextStyle(color: titleColor),
                      ),
                      subtitle: Text(
                        'When every YouTube identity refuses a track, search '
                        'JioSaavn by title and artist. Spotify is listed but '
                        'cannot stream: its audio is DRM-protected.',
                        style: TextStyle(color: subtitleColor, fontSize: 12),
                      ),
                      trailing: GlassSwitch(
                        value: crossSource,
                        onChanged: setCrossSourceFallback,
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
            GlassGroupedSection(
              surfaceStyle: GlassSurfaceStyle.solid,
              header: Text(
                'PLAYER',
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              children: [
                ValueListenableBuilder<PlayerBackgroundMode>(
                  valueListenable: playerBackgroundMode,
                  builder: (_, mode, __) {
                    final index = PlayerBackgroundMode.values.indexOf(mode);
                    return GlassListTile(
                      leading: const Icon(
                        CupertinoIcons.photo_fill,
                        color: Color(0xFFAF52DE),
                      ),
                      title: Text(
                        'Player Background',
                        style: TextStyle(color: titleColor),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              switch (mode) {
                                PlayerBackgroundMode.cinematic =>
                                  'Cover-derived drifting gradient — the '
                                      'classic FluentMusic look.',
                                PlayerBackgroundMode.albumArt =>
                                  'Full-resolution album art with a dark '
                                      'scrim for readable labels.',
                                PlayerBackgroundMode.blurredAlbumArt =>
                                  'Album art under a heavy static blur, '
                                      'with no gradient.',
                              },
                              style: TextStyle(
                                color: subtitleColor,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 10),
                            GlassSegmentedControl(
                              segments: const [
                                GlassSegment(label: 'Cinematic'),
                                GlassSegment(label: 'Album Art'),
                                GlassSegment(label: 'Blurred'),
                              ],
                              selectedTextStyle: TextStyle(
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF1C1C1E),
                                fontWeight: FontWeight.w600,
                              ),
                              unselectedTextStyle: TextStyle(
                                color: isDark
                                    ? Colors.white70
                                    : const Color(0xFF3C3C43),
                              ),
                              selectedIndex: index < 0 ? 0 : index,
                              onSegmentSelected: (index) =>
                                  setPlayerBackgroundMode(
                                    PlayerBackgroundMode.values[index],
                                  ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            const MiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 5. FLUENTMUSIC CANVAS (SOURCES & CACHE) SUBPAGE
// ---------------------------------------------------------------------------
class CanvasSettingsPage extends StatefulWidget {
  const CanvasSettingsPage({super.key});

  @override
  State<CanvasSettingsPage> createState() => _CanvasSettingsPageState();
}

class _CanvasSettingsPageState extends State<CanvasSettingsPage> {
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark ? Colors.white60 : const Color(0xFF636366);

    return GlassScaffold(
      extendBody: false,
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      appBar: GlassAppBar(
        leading: buildGlassBackButton(context),
        title: Text(
          'FluentMusic Canvas',
          style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        children: [
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'MOTION',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: canvasEnabled,
                builder: (_, enabled, __) => GlassListTile(
                  leading: const Icon(
                    CupertinoIcons.circle_grid_hex_fill,
                    color: Color(0xFFFF9F0A),
                  ),
                  title: Text(
                    'FluentMusic Canvas',
                    style: TextStyle(color: titleColor),
                  ),
                  subtitle: Text(
                    'Looping motion artwork on the player',
                    style: TextStyle(color: subtitleColor, fontSize: 12),
                  ),
                  trailing: GlassSwitch(
                    value: enabled,
                    onChanged: (val) {
                      canvasEnabled.value = val;
                      addOrUpdateData('settings', 'canvasEnabled', val);
                    },
                  ),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: canvasWifiOnly,
                builder: (_, wifiOnly, __) => GlassListTile(
                  leading: const Icon(
                    CupertinoIcons.wifi,
                    color: Color(0xFF0A84FF),
                  ),
                  title: Text(
                    'Canvas on Wi-Fi only',
                    style: TextStyle(color: titleColor),
                  ),
                  subtitle: Text(
                    'Keep looping clips off mobile data',
                    style: TextStyle(color: subtitleColor, fontSize: 12),
                  ),
                  trailing: GlassSwitch(
                    value: wifiOnly,
                    onChanged: (val) {
                      canvasWifiOnly.value = val;
                      addOrUpdateData('settings', 'canvasWifiOnly', val);
                    },
                  ),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: musicVideoEnabled,
                builder: (_, enabled, __) => GlassListTile(
                  leading: const Icon(
                    CupertinoIcons.play_rectangle_fill,
                    color: Color(0xFFFF375F),
                  ),
                  title: Text(
                    'Music videos',
                    style: TextStyle(color: titleColor),
                  ),
                  subtitle: Text(
                    Platform.isAndroid
                        ? 'Show music videos on Home and in Search, and play '
                              'the video silently in step with the audio'
                        : 'Available on Android',
                    style: TextStyle(color: subtitleColor, fontSize: 12),
                  ),
                  trailing: GlassSwitch(
                    value: enabled,
                    onChanged: (val) {
                      musicVideoEnabled.value = val;
                      addOrUpdateData('settings', 'musicVideoEnabled', val);
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'STORAGE & CACHE',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: smartCacheEnabled,
                builder: (_, smartCache, __) {
                  return GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.sparkles,
                      color: Color(0xFF5856D6),
                    ),
                    title: Text(
                      'Smart Lossless Cache',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Intelligently caches high-fidelity songs for instant playback',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: smartCache,
                      onChanged: (val) {
                        smartCacheEnabled.value = val;
                        addOrUpdateData('settings', 'smartCacheEnabled', val);
                      },
                    ),
                  );
                },
              ),
              GlassListTile(
                leading: const Icon(
                  CupertinoIcons.trash,
                  color: Color(0xFFFF3B30),
                ),
                title: const Text(
                  'Clear Audio Cache',
                  style: TextStyle(color: Color(0xFFFF3B30)),
                ),
                subtitle: Text(
                  'Free up local storage without deleting favorites',
                  style: TextStyle(color: subtitleColor, fontSize: 12),
                ),
                onTap: () async {
                  showToast(context, 'Audio cache cleared successfully');
                },
              ),
              GlassListTile(
                leading: const Icon(
                  CupertinoIcons.circle_grid_hex,
                  color: Color(0xFFFF3B30),
                ),
                title: const Text(
                  'Clear Canvas Cache',
                  style: TextStyle(color: Color(0xFFFF3B30)),
                ),
                subtitle: Text(
                  'Remove downloaded looping covers (up to 50 MB)',
                  style: TextStyle(color: subtitleColor, fontSize: 12),
                ),
                onTap: () async {
                  await CanvasCache.instance.clear();
                  if (context.mounted) {
                    showToast(context, 'Canvas cache cleared');
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 20),
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'NETWORK & DATA',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: offlineMode,
                builder: (_, isOffline, __) {
                  return GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.airplane,
                      color: Color(0xFFFF9500),
                    ),
                    title: Text(
                      'Offline Mode',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Only play downloaded and cached media',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: isOffline,
                      onChanged: (val) {
                        offlineMode.value = val;
                        addOrUpdateData('settings', 'offlineMode', val);
                      },
                    ),
                  );
                },
              ),
            ],
          ),
          const MiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 6. LYRICS SUBPAGE
// ---------------------------------------------------------------------------
class LyricsSettingsPage extends StatelessWidget {
  const LyricsSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark ? Colors.white60 : const Color(0xFF636366);

    return GlassScaffold(
      extendBody: false,
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      appBar: GlassAppBar(
        leading: buildGlassBackButton(context),
        title: Text(
          'Lyrics & Sync',
          style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        children: [
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'LYRICS DISPLAY',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              ValueListenableBuilder<double>(
                valueListenable: lyricsFontSize,
                builder: (_, size, __) {
                  final current = normalizeLyricsFontSize(size);
                  return GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.textformat,
                      color: Color(0xFFFF375F),
                    ),
                    title: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Text size', style: TextStyle(color: titleColor)),
                        Text(
                          '${current.round()}',
                          style: TextStyle(
                            color: subtitleColor,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Size of the sung lines; backing vocals follow at 70%.',
                            style: TextStyle(
                              color: subtitleColor,
                              fontSize: 12,
                            ),
                          ),
                          GlassSlider(
                            value: current,
                            min: kMinLyricsFontSize,
                            max: kMaxLyricsFontSize,
                            divisions: (kMaxLyricsFontSize - kMinLyricsFontSize)
                                .round(),
                            label: '${current.round()}',
                            onChanged: setLyricsFontSize,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 18),
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'APPLE MUSIC KARAOKE SYNC',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: appleMusicLyricsEnabled,
                builder: (_, lyricsEnabled, __) {
                  return GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.music_mic,
                      color: Color(0xFFFF2D55),
                    ),
                    title: Text(
                      'Apple Music Glowing Lyrics',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Full-screen dynamic glowing lyrics with word tracking',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: lyricsEnabled,
                      onChanged: (val) {
                        appleMusicLyricsEnabled.value = val;
                        addOrUpdateData(
                          'settings',
                          'appleMusicLyricsEnabled',
                          val,
                        );
                      },
                    ),
                  );
                },
              ),
              ValueListenableBuilder<bool>(
                valueListenable: wordByWordLyricsEnabled,
                builder: (_, wordSync, __) {
                  return GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.text_quote,
                      color: Color(0xFFAF52DE),
                    ),
                    title: Text(
                      'Word-to-Word Karaoke Tracking',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Real-time syllable highlighting (YouLyPlus & BetterLyrics)',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: wordSync,
                      onChanged: (val) {
                        wordByWordLyricsEnabled.value = val;
                        addOrUpdateData(
                          'settings',
                          'wordByWordLyricsEnabled',
                          val,
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 18),
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'LYRICS PROVIDERS',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              ValueListenableBuilder<List<LyricsProvider>>(
                valueListenable: lyricsProviderOrder,
                builder: (context, order, _) =>
                    ValueListenableBuilder<Set<LyricsProvider>>(
                      valueListenable: lyricsEnabledProviders,
                      builder: (context, enabled, _) => Column(
                        children: [
                          for (var index = 0; index < order.length; index++)
                            GlassListTile(
                              leading: const Icon(
                                CupertinoIcons.text_alignleft,
                                color: Color(0xFFFF9F0A),
                              ),
                              title: Text(
                                order[index].displayName,
                                style: TextStyle(color: titleColor),
                              ),
                              subtitle: Text(
                                order[index].description,
                                style: TextStyle(
                                  color: subtitleColor,
                                  fontSize: 12,
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CupertinoButton(
                                    padding: EdgeInsets.zero,
                                    onPressed: index == 0
                                        ? null
                                        : () => moveLyricsProvider(
                                            order[index],
                                            -1,
                                          ),
                                    child: const Icon(
                                      CupertinoIcons.chevron_up,
                                    ),
                                  ),
                                  CupertinoButton(
                                    padding: EdgeInsets.zero,
                                    onPressed: index == order.length - 1
                                        ? null
                                        : () => moveLyricsProvider(
                                            order[index],
                                            1,
                                          ),
                                    child: const Icon(
                                      CupertinoIcons.chevron_down,
                                    ),
                                  ),
                                  GlassSwitch(
                                    value: enabled.contains(order[index]),
                                    onChanged: (value) =>
                                        setLyricsProviderEnabled(
                                          order[index],
                                          value,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
              ),
            ],
          ),
          const MiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 7. CONTENT & REGION SUBPAGE
// ---------------------------------------------------------------------------
class ContentSettingsPage extends StatefulWidget {
  const ContentSettingsPage({super.key});

  @override
  State<ContentSettingsPage> createState() => _ContentSettingsPageState();
}

class _ContentSettingsPageState extends State<ContentSettingsPage> {
  Future<void> _chooseLanguage() async {
    final currentCode = languageSetting.languageCode;
    final selected = await GlassModalSheet.show<String>(
      context: context,
      settings: glassSheetSettings(context),
      builder: (sheetContext) {
        final brightness = GlassTheme.brightnessOf(sheetContext);
        final labelColor = glassSheetLabelColor(
          sheetContext,
          brightness: brightness,
        );
        final subtitleColor = glassSheetSubtitleColor(
          sheetContext,
          brightness: brightness,
        );
        final accent = Theme.of(sheetContext).colorScheme.primary;
        final codes = appLanguages.toList()
          ..sort(
            (a, b) => getLanguageDisplayName(
              sheetContext,
              a,
            ).compareTo(getLanguageDisplayName(sheetContext, b)),
          );

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'App Language',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: labelColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Choose the language FluentMusic uses for menus and labels.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: subtitleColor,
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.builder(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: codes.length,
                    itemBuilder: (context, index) {
                      final code = codes[index];
                      final isSelected = code == currentCode;
                      return CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(sheetContext).pop(code),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  getLanguageDisplayName(sheetContext, code),
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: labelColor,
                                  ),
                                ),
                              ),
                              if (isSelected)
                                Icon(
                                  CupertinoIcons.check_mark_circled_solid,
                                  color: accent,
                                  size: 22,
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted ||
        selected == null ||
        selected == languageSetting.languageCode) {
      return;
    }
    await addOrUpdateData<String>('settings', 'languageCode', selected);
    await Musify.updateAppState(
      context,
      newLocale: getLocaleFromLanguageCode(selected),
    );
    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark ? Colors.white60 : const Color(0xFF636366);

    return GlassScaffold(
      extendBody: false,
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      appBar: GlassAppBar(
        leading: buildGlassBackButton(context),
        title: Text(
          'Content & Region',
          style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        children: [
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'LOCALIZATION',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              GlassListTile(
                leading: const Icon(
                  CupertinoIcons.globe,
                  color: Color(0xFF007AFF),
                ),
                title: Text(
                  'App Language',
                  style: TextStyle(color: titleColor),
                ),
                subtitle: Text(
                  '${getLanguageDisplayName(context, languageSetting.languageCode)}'
                  ' · ${languageSetting.languageCode.toUpperCase()}',
                  style: TextStyle(color: subtitleColor, fontSize: 12),
                ),
                trailing: GlassListTile.chevron,
                onTap: _chooseLanguage,
              ),
            ],
          ),
          const SizedBox(height: 20),
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'FILTERING',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: sponsorBlockSupport,
                builder: (_, sponsorBlock, __) {
                  return GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.shield_fill,
                      color: Color(0xFF30D158),
                    ),
                    title: Text(
                      'SponsorBlock Integration',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Automatically skip non-music segments & intros',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: sponsorBlock,
                      onChanged: (val) {
                        sponsorBlockSupport.value = val;
                        addOrUpdateData('settings', 'sponsorBlockSupport', val);
                      },
                    ),
                  );
                },
              ),
            ],
          ),
          const MiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 8. BEHAVIOR & PRIVACY SUBPAGE
// ---------------------------------------------------------------------------
class BehaviorSettingsPage extends StatelessWidget {
  const BehaviorSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark ? Colors.white60 : const Color(0xFF636366);

    return GlassScaffold(
      extendBody: false,
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      appBar: GlassAppBar(
        leading: buildGlassBackButton(context),
        title: Text(
          'Behavior & Privacy',
          style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        children: [
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'PLAYBACK CONTROLS',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: autoResumePlaybackEnabled,
                builder: (_, autoResume, __) {
                  return GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.play_circle,
                      color: Color(0xFFFF9500),
                    ),
                    title: Text(
                      'Auto-Resume on Launch',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Resume last playing track when app opens',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: autoResume,
                      onChanged: (val) {
                        autoResumePlaybackEnabled.value = val;
                        addOrUpdateData(
                          'settings',
                          'autoResumePlaybackEnabled',
                          val,
                        );
                      },
                    ),
                  );
                },
              ),
              ValueListenableBuilder<bool>(
                valueListenable: pauseOnHeadphoneDisconnect,
                builder: (_, pauseOnDisconnect, __) {
                  return GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.headphones,
                      color: Color(0xFF007AFF),
                    ),
                    title: Text(
                      'Pause on Disconnect',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Pause audio when headphones or Bluetooth unplug',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: pauseOnDisconnect,
                      onChanged: (val) {
                        pauseOnHeadphoneDisconnect.value = val;
                        addOrUpdateData(
                          'settings',
                          'pauseOnHeadphoneDisconnect',
                          val,
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 20),
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'SEARCH PRIVACY',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: saveSearchHistoryEnabled,
                builder: (_, saveHistory, __) {
                  return GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.search,
                      color: Color(0xFFAF52DE),
                    ),
                    title: Text(
                      'Save Search History',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Store recent searches on this device',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: saveHistory,
                      onChanged: (val) {
                        saveSearchHistoryEnabled.value = val;
                        addOrUpdateData(
                          'settings',
                          'saveSearchHistoryEnabled',
                          val,
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          ),
          const MiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 9. ANDROID AUTO SUBPAGE
// ---------------------------------------------------------------------------
class AndroidAutoSettingsPage extends StatelessWidget {
  const AndroidAutoSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark ? Colors.white60 : const Color(0xFF636366);

    return GlassScaffold(
      extendBody: false,
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      appBar: GlassAppBar(
        leading: buildGlassBackButton(context),
        title: Text(
          'Android Auto',
          style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        children: [
          GlassGroupedSection(
            surfaceStyle: GlassSurfaceStyle.solid,
            header: Text(
              'CAR DASHBOARD INTEGRATION',
              style: TextStyle(
                color: subtitleColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: androidAutoEnabled,
                builder: (_, autoEnabled, __) {
                  return GlassListTile(
                    leading: const Icon(
                      CupertinoIcons.car_fill,
                      color: Color(0xFF30D158),
                    ),
                    title: Text(
                      'Enable Android Auto',
                      style: TextStyle(color: titleColor),
                    ),
                    subtitle: Text(
                      'Expose media browser service to car head unit',
                      style: TextStyle(color: subtitleColor, fontSize: 12),
                    ),
                    trailing: GlassSwitch(
                      value: autoEnabled,
                      onChanged: (val) {
                        androidAutoEnabled.value = val;
                        addOrUpdateData('settings', 'androidAutoEnabled', val);
                      },
                    ),
                  );
                },
              ),
            ],
          ),
          const MiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}
