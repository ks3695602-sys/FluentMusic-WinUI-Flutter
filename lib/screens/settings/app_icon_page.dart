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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors, InkWell, Material, Theme;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:musify/screens/settings/settings_subpages.dart';
import 'package:musify/services/app_icon_service.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Picker for the Android home-screen icon, mirroring the 18 Windows styles.
class AppIconPage extends StatefulWidget {
  const AppIconPage({super.key});

  @override
  State<AppIconPage> createState() => _AppIconPageState();
}

class _AppIconPageState extends State<AppIconPage> {
  String? _applying;

  @override
  void initState() {
    super.initState();
    if (AppIconService.isPlatformSupported) {
      unawaited(AppIconService.syncFromPlatform());
    }
  }

  Future<void> _select(AppIconStyle style) async {
    if (_applying != null) return;
    if (appIconStyleSetting.value == style.id) return;

    setState(() => _applying = style.id);
    final applied = await AppIconService.applyIconStyle(style.id);
    if (!mounted) return;
    setState(() => _applying = null);
    if (applied) {
      showToast(context, '${style.name} applied to your home screen');
    } else {
      showToast(
        context,
        "Couldn't change the home screen icon on this device",
        icon: FluentIcons.error_circle_20_regular,
      );
    }
  }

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
          'App Icon',
          style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
        ),
      ),
      body: ValueListenableBuilder<String>(
        valueListenable: appIconStyleSetting,
        builder: (context, selectedId, _) {
          final selected = AppIconStyle.resolve(selectedId);
          return ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              _IconPreviewCard(
                style: selected,
                isDark: isDark,
                titleColor: titleColor,
                subtitleColor: subtitleColor,
              ),
              const SizedBox(height: 22),
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 10),
                child: Text(
                  'CHOOSE A STYLE',
                  style: TextStyle(
                    color: subtitleColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                primary: false,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: appIconStyles.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: 132,
                ),
                itemBuilder: (context, index) {
                  final style = appIconStyles[index];
                  return _AppIconTile(
                    style: style,
                    isDark: isDark,
                    selected: style.id == selected.id,
                    busy: _applying == style.id,
                    onTap: () => _select(style),
                  );
                },
              ),
              if (!AppIconService.isPlatformSupported)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    'Switching the home-screen icon is available on Android. '
                    'This device keeps the bundled icon.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: subtitleColor,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              const MiniPlayerBottomSpace(),
            ],
          );
        },
      ),
    );
  }
}

class _IconPreviewCard extends StatelessWidget {
  const _IconPreviewCard({
    required this.style,
    required this.isDark,
    required this.titleColor,
    required this.subtitleColor,
  });

  final AppIconStyle style;
  final bool isDark;
  final Color titleColor;
  final Color subtitleColor;

  @override
  Widget build(BuildContext context) {
    final cardColor = isDark ? const Color(0xFF1C1C1E) : Colors.white;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : const Color(0x0F000000),
          width: 0.7,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.16),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(style.assetPath, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  style.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Home screen & launcher icon',
                  style: TextStyle(fontSize: 12.5, color: subtitleColor),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your launcher may take a moment to refresh the icon.',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.3,
                    color: subtitleColor.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AppIconTile extends StatelessWidget {
  const _AppIconTile({
    required this.style,
    required this.isDark,
    required this.selected,
    required this.busy,
    required this.onTap,
  });

  final AppIconStyle style;
  final bool isDark;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cardColor = isDark ? const Color(0xFF1C1C1E) : Colors.white;
    final titleColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark ? Colors.white70 : const Color(0xFF636366);
    const accent = Color(0xFF0A84FF);

    return Semantics(
      button: true,
      selected: selected,
      label: style.name,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: busy ? null : onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected
                    ? accent
                    : (isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : const Color(0x0F000000)),
                width: selected ? 2 : 0.8,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: Image.asset(
                        style.assetPath,
                        width: 58,
                        height: 58,
                        fit: BoxFit.cover,
                        cacheWidth: 128,
                      ),
                    ),
                    if (busy)
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.32),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: const Center(
                          child: CupertinoActivityIndicator(
                            color: Colors.white,
                            radius: 11,
                          ),
                        ),
                      )
                    else if (selected)
                      Positioned(
                        right: -5,
                        bottom: -5,
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                            border: Border.all(color: cardColor, width: 2),
                          ),
                          child: const Icon(
                            CupertinoIcons.checkmark_alt,
                            size: 11,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  style.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? titleColor : subtitleColor,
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
