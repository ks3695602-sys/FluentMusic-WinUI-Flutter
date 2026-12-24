/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/cupertino.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/version.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/screens/settings/settings_subpages.dart'
    show buildGlassBackButton, buildSubpageBackground;
import 'package:musify/services/app_info.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/url_launcher.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  Future<void> _openUrl(BuildContext context, String url) async {
    try {
      await launchURL(Uri.parse(url));
    } catch (_) {
      if (context.mounted) {
        showToast(context, 'Could not open the link.');
      }
    }
  }

  void _openLicenses(BuildContext context) {
    Navigator.of(context, rootNavigator: true).push(
      CupertinoPageRoute<void>(
        builder: (_) => LicensePage(
          applicationName: 'FluentMusic',
          applicationVersion: AppInfo.version,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1C1C1E) : CupertinoColors.white;
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.6)
        : const Color(0xFF6C6C70);
    final borderColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.06)
        : const Color(0x0F000000);
    final accentColor = Theme.of(context).colorScheme.primary;

    return GlassScaffold(
      extendBody: false,
      contentAwareBrightness: true,
      background: buildSubpageBackground(isDark),
      appBar: GlassAppBar(
        leading: buildGlassBackButton(context),
        title: Text(
          context.l10n?.about ?? 'About',
          style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
        ),
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: borderColor, width: 0.8),
                      boxShadow: [
                        BoxShadow(
                          color: CupertinoColors.black.withValues(alpha: 0.14),
                          blurRadius: 22,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.asset(
                      'assets/icons/ic_launcher.png',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Icon(
                        CupertinoIcons.music_note_2,
                        size: 38,
                        color: accentColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'FluentMusic',
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Calm, image-led music player',
                    style: TextStyle(
                      color: subtitleColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? CupertinoColors.white.withValues(alpha: 0.09)
                          : CupertinoColors.black.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      AppInfo.versionWithBuild,
                      style: TextStyle(
                        color: isDark
                            ? CupertinoColors.white.withValues(alpha: 0.86)
                            : const Color(0xFF3A3A3C),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),

            _AboutCard(
              cardColor: cardColor,
              borderColor: borderColor,
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.network(
                        'https://github.com/ks3695602-sys.png',
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Image.asset(
                          'assets/icons/ic_launcher.png',
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'jaypakash sahu',
                            style: TextStyle(
                              color: titleColor,
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'FluentMusic Lead Developer',
                            style: TextStyle(
                              color: accentColor,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Windows & Android experiences',
                            style: TextStyle(
                              color: subtitleColor,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _SocialButton(
                      icon: FluentIcons.code_24_filled,
                      tooltip: 'GitHub profile',
                      onPressed: () =>
                          _openUrl(context, 'https://github.com/ks3695602-sys'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),

            _SectionLabel(label: 'Project', color: subtitleColor),
            _AboutCard(
              cardColor: cardColor,
              borderColor: borderColor,
              child: Column(
                children: [
                  _AboutLinkTile(
                    icon: CupertinoIcons.arrow_counterclockwise,
                    tint: const Color(0xFFFA2D48),
                    title: 'Replay welcome screen',
                    subtitle: 'Run the first-time setup again',
                    titleColor: titleColor,
                    subtitleColor: subtitleColor,
                    onTap: NavigationManager.replayWelcome,
                  ),
                  _cardDivider(borderColor),
                  _AboutLinkTile(
                    icon: FluentIcons.code_24_filled,
                    tint: const Color(0xFF8E8E93),
                    title: 'GitHub repository',
                    subtitle: 'FluentMusic for Windows & Android',
                    titleColor: titleColor,
                    subtitleColor: subtitleColor,
                    onTap: () => _openUrl(context, appRepoUrl),
                  ),
                  _cardDivider(borderColor),
                  _AboutLinkTile(
                    icon: CupertinoIcons.arrow_down_circle_fill,
                    tint: const Color(0xFF30D158),
                    title: 'Releases & changelog',
                    subtitle: 'Latest builds and release notes',
                    titleColor: titleColor,
                    subtitleColor: subtitleColor,
                    onTap: () => _openUrl(context, appReleasesUrl),
                  ),
                  _cardDivider(borderColor),
                  _AboutLinkTile(
                    icon: CupertinoIcons.doc_text_fill,
                    tint: const Color(0xFF0A84FF),
                    title: 'Open-source licenses',
                    subtitle: 'Third-party packages and notices',
                    titleColor: titleColor,
                    subtitleColor: subtitleColor,
                    onTap: () => _openLicenses(context),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            _SectionLabel(label: 'Credits', color: subtitleColor),
            _AboutCard(
              cardColor: cardColor,
              borderColor: borderColor,
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Built on Musify by Valeri Gokadze, with Liquid Glass '
                      'powered by the open-source liquid_glass_widgets '
                      'package. The Windows counterpart is built with WinUI 3.',
                      style: TextStyle(
                        color: subtitleColor,
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Free software · GPL-3.0',
                      style: TextStyle(
                        color: isDark
                            ? CupertinoColors.white.withValues(alpha: 0.78)
                            : const Color(0xFF3A3A3C),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Center(
              child: Text(
                'Made with care for music lovers.',
                style: TextStyle(
                  color: subtitleColor.withValues(alpha: 0.8),
                  fontSize: 11.5,
                ),
              ),
            ),
            const MiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }

  Widget _cardDivider(Color color) {
    return Divider(height: 1, indent: 58, thickness: 0.6, color: color);
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.7,
          color: color,
        ),
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard({
    required this.cardColor,
    required this.borderColor,
    required this.child,
  });

  final Color cardColor;
  final Color borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 0.7),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _AboutLinkTile extends StatelessWidget {
  const _AboutLinkTile({
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.titleColor,
    required this.subtitleColor,
    required this.onTap,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final String subtitle;
  final Color titleColor;
  final Color subtitleColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 64,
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
              child: Icon(icon, size: 18, color: CupertinoColors.white),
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
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: titleColor,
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
                      color: subtitleColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 15,
              color: subtitleColor.withValues(alpha: 0.6),
            ),
            const SizedBox(width: 14),
          ],
        ),
      ),
    );
  }
}

class _SocialButton extends StatelessWidget {
  const _SocialButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: isDark
          ? CupertinoColors.white.withValues(alpha: 0.10)
          : colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(
              icon,
              size: 19,
              color: isDark ? CupertinoColors.white : colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}
