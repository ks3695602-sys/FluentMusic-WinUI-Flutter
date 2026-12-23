/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     FluentMusic by jaypakash sahu
 *     https://github.com/ks3695602-sys/FluentMusic-Flutter
 */

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart'
    show Colors, Divider, InkWell, Material, Theme, showAboutDialog;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:musify/constants/version.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/screens/settings/account_page.dart';
import 'package:musify/screens/settings/settings_subpages.dart';
import 'package:musify/screens/settings/stream_diagnostics_page.dart';
import 'package:musify/screens/settings/updates_page.dart';
import 'package:musify/widgets/chrome/fluent_page_header.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.6)
        : const Color(0xFF8E8E93);
    void open(Widget page) {
      Navigator.of(
        context,
        rootNavigator: true,
      ).push(CupertinoPageRoute<void>(builder: (_) => page));
    }

    return GlassScaffold(
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: FluentPageHeaderDelegate(
                title: context.l10n?.settings ?? 'Settings',
                subtitle: 'FluentMusic $appVersion · Liquid Glass edition',
                isDark: isDark,
                expandedExtent: 108,
                actions: [
                  FluentHeaderAction(
                    icon: Icon(
                      CupertinoIcons.person_crop_circle,
                      color: titleColor,
                      size: 22,
                    ),
                    onPressed: () => open(const AccountSettingsPage()),
                    semanticLabel: 'Open account settings',
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.08,
                ),
                delegate: SliverChildListDelegate([
                  _FeatureCard(
                    title: 'Appearance',
                    subtitle: 'Themes, layout and Glass Lab',
                    icon: CupertinoIcons.paintbrush_fill,
                    colors: const [Color(0xFF6C63FF), Color(0xFF4B45D6)],
                    onTap: () => open(const AppearanceSettingsPage()),
                  ),
                  _FeatureCard(
                    title: 'Playback',
                    subtitle: 'Audio behavior, crossfade and background play',
                    icon: CupertinoIcons.music_note_2,
                    colors: const [Color(0xFFF0445A), Color(0xFFC81E3A)],
                    onTap: () => open(const PlaybackSettingsPage()),
                  ),
                  _FeatureCard(
                    title: 'Lyrics',
                    subtitle: 'Providers, translation and timed lyrics',
                    icon: CupertinoIcons.doc_text_fill,
                    colors: const [Color(0xFFFF8A3D), Color(0xFFE8590C)],
                    onTap: () => open(const LyricsSettingsPage()),
                  ),
                  _FeatureCard(
                    title: 'Listening Stats',
                    subtitle: 'Top songs, artists and playback history',
                    icon: CupertinoIcons.chart_bar_fill,
                    colors: const [Color(0xFF2F8BFF), Color(0xFF0A5BD6)],
                    onTap: () => open(const ListeningStatsSettingsPage()),
                  ),
                ]),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 22, 16, 28),
              sliver: SliverList.list(
                children: [
                  _SettingsSection(
                    header: 'Your stuff',
                    children: [
                      _SettingsTile(
                        title: 'Account',
                        subtitle: 'Optional sign-in for library sync',
                        icon: CupertinoIcons.person_fill,
                        tint: const Color(0xFFFF453A),
                        onTap: () => open(const AccountSettingsPage()),
                      ),
                      _SettingsTile(
                        title: 'FluentMusic Canvas',
                        subtitle: 'Sources, mobile data and cache',
                        icon: CupertinoIcons.circle_grid_hex_fill,
                        tint: const Color(0xFFFF9F0A),
                        onTap: () => open(const CanvasSettingsPage()),
                      ),
                    ],
                  ),

                  _SettingsSection(
                    header: 'Player & content',
                    children: [
                      _SettingsTile(
                        title: 'Content',
                        subtitle: 'Language, country, recommendations',
                        icon: CupertinoIcons.globe,
                        tint: const Color(0xFF32D74B),
                        onTap: () => open(const ContentSettingsPage()),
                      ),
                      _SettingsTile(
                        title: 'Behaviour',
                        subtitle: 'History, defaults and privacy',
                        icon: CupertinoIcons.slider_horizontal_3,
                        tint: const Color(0xFFFFD60A),
                        onTap: () => open(const BehaviorSettingsPage()),
                      ),
                    ],
                  ),

                  _SettingsSection(
                    header: 'Integration',
                    children: [
                      _SettingsTile(
                        title: 'Android Auto',
                        subtitle: 'Driving playback and data use',
                        icon: CupertinoIcons.car_fill,
                        tint: const Color(0xFF30D158),
                        onTap: () => open(const AndroidAutoSettingsPage()),
                      ),
                      _SettingsTile(
                        title: 'Stream diagnostics',
                        subtitle: 'Check playback sources and audio health',
                        icon: CupertinoIcons.waveform,
                        tint: const Color(0xFFBF5AF2),
                        onTap: () => open(const StreamDiagnosticsPage()),
                      ),
                    ],
                  ),

                  _SettingsSection(
                    header: 'About',
                    children: [
                      _SettingsTile(
                        title: 'Updates',
                        subtitle: 'Version, release notes and changelog',
                        icon: CupertinoIcons.arrow_down_circle_fill,
                        tint: const Color(0xFF30D158),
                        badge: appVersion,
                        onTap: () => open(const UpdatesSettingsPage()),
                      ),
                      _SettingsTile(
                        title: 'About',
                        subtitle: 'App info, licenses and contributors',
                        icon: CupertinoIcons.info_circle_fill,
                        tint: const Color(0xFF8E8E93),
                        onTap: () => showAboutDialog(
                          context: context,
                          applicationName: 'FluentMusic',
                          applicationVersion: appVersion,
                          applicationLegalese: 'Liquid Glass edition',
                          applicationIcon: Icon(
                            CupertinoIcons.music_note_2,
                            size: 42,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          children: [
                            const SizedBox(height: 12),
                            Text(
                              'A calm, image-led music player with a liquid '
                              'glass chrome. Built with Flutter.',
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: subtitleColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 4),
                  Center(
                    child: Text(
                      'v$appVersion · built with an unhealthy amount of glass',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: subtitleColor.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const MiniPlayerBottomSpace(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A large coloured entry point for the four most-used settings areas.
class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: Colors.white, size: 19),
                ),
                const Spacer(),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 11.5,
                    height: 1.25,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One solid inset-grouped card. Content surfaces stay glass-free.
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.header, required this.children});

  final String header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF1C1C1E) : CupertinoColors.white;
    final divider = isDark
        ? CupertinoColors.white.withValues(alpha: 0.08)
        : const Color(0x14000000);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              header.toUpperCase(),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
                color: isDark
                    ? CupertinoColors.white.withValues(alpha: 0.48)
                    : const Color(0xFF6C6C70),
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark
                    ? CupertinoColors.white.withValues(alpha: 0.06)
                    : const Color(0x0F000000),
                width: 0.7,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) Divider(height: 1, indent: 58, color: divider),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A single tappable row inside a [_SettingsSection].
class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tint,
    required this.onTap,
    this.badge,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color tint;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondary = isDark
        ? CupertinoColors.white.withValues(alpha: 0.55)
        : const Color(0xFF6C6C70);
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 66,
        child: Row(
          children: [
            const SizedBox(width: 14),
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, size: 19, color: CupertinoColors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: isDark
                          ? CupertinoColors.white
                          : const Color(0xFF1C1C1E),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.25,
                      color: secondary,
                    ),
                  ),
                ],
              ),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isDark
                      ? CupertinoColors.white.withValues(alpha: 0.10)
                      : const Color(0x0F000000),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badge!,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: secondary,
                  ),
                ),
              ),
            const SizedBox(width: 8),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 15,
              color: isDark
                  ? CupertinoColors.white.withValues(alpha: 0.35)
                  : const Color(0xFFC7C7CC),
            ),
            const SizedBox(width: 14),
          ],
        ),
      ),
    );
  }
}
