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

import 'package:flutter/cupertino.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/widgets/song_glass_menu.dart';
import 'package:musify/widgets/top_picks/top_pick_artwork.dart';

/// The three editorial layouts used by the Top Picks row.
///
/// Rotating the layouts keeps the shelf from reading like a grid of album
/// covers while preserving a single card size and tap target.
enum TopPickCardVariant { hero, collage, typographic }

/// One large editorial card for “Top Picks for You”.
///
/// The layout is chosen from both the rotation index and the source artwork
/// quality: a low-resolution cover is never asked to fill the card.
class TopPickCard extends StatelessWidget {
  const TopPickCard({
    required this.song,
    required this.index,
    required this.collageSongs,
    required this.onTap,
    super.key,
  });

  final dynamic song;
  final int index;

  /// Rotated slice of the row used by the collage variant. The current pick is
  /// always first, followed by its neighbours.
  final List<dynamic> collageSongs;
  final VoidCallback onTap;

  static TopPickCardVariant variantFor(
    int index,
    TopPickArtworkQuality quality,
  ) {
    final rotation = index % 3;
    if (quality == TopPickArtworkQuality.high) {
      return switch (rotation) {
        0 => TopPickCardVariant.hero,
        1 => TopPickCardVariant.collage,
        _ => TopPickCardVariant.typographic,
      };
    }
    // Medium art is fine inside a small collage panel, never full bleed.
    if (quality == TopPickArtworkQuality.medium) {
      return rotation == 0
          ? TopPickCardVariant.collage
          : TopPickCardVariant.typographic;
    }
    return TopPickCardVariant.typographic;
  }

  @override
  Widget build(BuildContext context) {
    final title = _titleOf(song);
    final artist = _artistOf(song);
    final quality = topPickArtworkQuality(song);
    final variant = variantFor(index, quality);
    final label = artist.isEmpty ? title : '$title, $artist';

    return Semantics(
      button: true,
      label: label,
      child: SongGlassMenu(
        song: song,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return switch (variant) {
                TopPickCardVariant.hero => _HeroCard(
                  song: song,
                  title: title,
                  artist: artist,
                  width: width,
                ),
                TopPickCardVariant.collage => _CollageCard(
                  songs: _padCollage(collageSongs, song),
                  title: title,
                  artist: artist,
                  width: width,
                ),
                TopPickCardVariant.typographic => _TypographicCard(
                  song: song,
                  title: title,
                  artist: artist,
                  width: width,
                ),
              };
            },
          ),
        ),
      ),
    );
  }
}

List<dynamic> _padCollage(List<dynamic> source, dynamic fallback) {
  final base = source.where((item) => item != null).toList(growable: false);
  if (base.isEmpty) return [fallback, fallback, fallback];
  return List<dynamic>.generate(3, (index) => base[index % base.length]);
}

String _titleOf(dynamic song) =>
    song is Map ? (song['title'] ?? '').toString() : '';

String _artistOf(dynamic song) => song is Map
    ? (song['artist'] ?? song['author'] ?? song['videoAuthor'] ?? '').toString()
    : '';

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.song,
    required this.title,
    required this.artist,
    required this.width,
  });

  final dynamic song;
  final String title;
  final String artist;
  final double width;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        fit: StackFit.expand,
        children: [
          TopPickArtwork(
            media: song,
            fallbackTitle: title,
            fallbackArtist: artist,
            decodeWidth: width,
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x00000000),
                  Color(0x14000000),
                  Color(0xB8000000),
                  Color(0xF2000000),
                ],
                stops: [0.0, 0.36, 0.72, 1.0],
              ),
            ),
          ),
          const Positioned(
            top: 12,
            left: 12,
            child: _EditorialPill(label: 'TOP PICK'),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: CupertinoColors.black.withValues(alpha: 0.42),
                border: Border.all(
                  color: CupertinoColors.white.withValues(alpha: 0.22),
                ),
              ),
              child: const SizedBox(
                width: 34,
                height: 34,
                child: Icon(
                  CupertinoIcons.play_fill,
                  size: 14,
                  color: CupertinoColors.white,
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: _OverlayText(
              eyebrow: 'Made for you',
              title: title,
              artist: artist,
              titleSize: 24,
            ),
          ),
        ],
      ),
    );
  }
}

class _CollageCard extends StatelessWidget {
  const _CollageCard({
    required this.songs,
    required this.title,
    required this.artist,
    required this.width,
  });

  final List<dynamic> songs;
  final String title;
  final String artist;
  final double width;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final footerColor = isDark
        ? const Color(0xFF141416)
        : const Color(0xFFF2F2F5);
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final subColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.62)
        : const Color(0xFF636366);

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: footerColor,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 7,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(9, 9, 9, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 6,
                      child: _CollagePanel(
                        song: songs[0],
                        radius: const BorderRadius.only(
                          topLeft: Radius.circular(15),
                          bottomLeft: Radius.circular(15),
                          topRight: Radius.circular(8),
                          bottomRight: Radius.circular(8),
                        ),
                        decodeWidth: width * 0.56,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _CollagePanel(
                              song: songs[1],
                              radius: const BorderRadius.only(
                                topLeft: Radius.circular(8),
                                bottomLeft: Radius.circular(8),
                                topRight: Radius.circular(15),
                                bottomRight: Radius.circular(8),
                              ),
                              decodeWidth: width * 0.4,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Expanded(
                            child: _CollagePanel(
                              song: songs[2],
                              radius: const BorderRadius.only(
                                topLeft: Radius.circular(8),
                                bottomLeft: Radius.circular(8),
                                topRight: Radius.circular(8),
                                bottomRight: Radius.circular(15),
                              ),
                              decodeWidth: width * 0.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              flex: 4,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 14, 12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Eyebrow(label: 'MADE FOR YOUR ROTATION', color: subColor),
                    const SizedBox(height: 5),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 21,
                        height: 1.08,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: titleColor,
                      ),
                    ),
                    if (artist.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: subColor,
                              ),
                            ),
                          ),
                          Icon(
                            CupertinoIcons.play_circle_fill,
                            size: 20,
                            color: titleColor.withValues(alpha: 0.72),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollagePanel extends StatelessWidget {
  const _CollagePanel({
    required this.song,
    required this.radius,
    required this.decodeWidth,
  });

  final dynamic song;
  final BorderRadius radius;
  final double decodeWidth;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: radius,
      child: TopPickArtwork(
        media: song,
        fallbackTitle: _titleOf(song),
        fallbackArtist: _artistOf(song),
        decodeWidth: decodeWidth,
        showMonogram: false,
      ),
    );
  }
}

class _TypographicCard extends StatelessWidget {
  const _TypographicCard({
    required this.song,
    required this.title,
    required this.artist,
    required this.width,
  });

  final dynamic song;
  final String title;
  final String artist;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = topPickPaletteFor('$title|$artist');
    final monogram = topPickMonogram(title, artist);
    final hasArtwork = topPickArtworkUrl(song) != null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasArtwork)
            TopPickArtwork(
              media: song,
              fallbackTitle: title,
              fallbackArtist: artist,
              decodeWidth: width,
            )
          else ...[
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors,
                ),
              ),
            ),
            Positioned(
              right: -26,
              top: -34,
              child: _GlowOrb(color: colors.last, size: 190),
            ),
            Positioned(
              left: -50,
              bottom: -70,
              child: _GlowOrb(color: colors.first, size: 230),
            ),
            Positioned(
              right: -14,
              bottom: -40,
              child: Text(
                monogram,
                style: TextStyle(
                  fontSize: 168,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -8,
                  color: CupertinoColors.white.withValues(alpha: 0.14),
                ),
              ),
            ),
          ],
          if (hasArtwork)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x33000000),
                    Color(0x00000000),
                    Color(0x99000000),
                    Color(0xF0000000),
                  ],
                  stops: [0.0, 0.32, 0.68, 1.0],
                ),
              ),
            ),
          const Positioned(
            top: 12,
            left: 12,
            child: _EditorialPill(label: 'FOR YOU'),
          ),
          if (hasArtwork)
            Positioned(
              top: 12,
              right: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: CupertinoColors.black.withValues(alpha: 0.42),
                  border: Border.all(
                    color: CupertinoColors.white.withValues(alpha: 0.22),
                  ),
                ),
                child: const SizedBox(
                  width: 34,
                  height: 34,
                  child: Icon(
                    CupertinoIcons.play_fill,
                    size: 14,
                    color: CupertinoColors.white,
                  ),
                ),
              ),
            ),
          Positioned(
            left: 18,
            right: 18,
            bottom: 18,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  artist.isEmpty ? 'FLUENTMUSIC EDIT' : 'BECAUSE YOU LIKE',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                    color: CupertinoColors.white.withValues(alpha: 0.62),
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 26,
                    height: 1.02,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.7,
                    color: CupertinoColors.white,
                  ),
                ),
                if (artist.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: CupertinoColors.white.withValues(alpha: 0.74),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayText extends StatelessWidget {
  const _OverlayText({
    required this.eyebrow,
    required this.title,
    required this.artist,
    required this.titleSize,
  });

  final String eyebrow;
  final String title;
  final String artist;
  final double titleSize;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Eyebrow(
          label: eyebrow.toUpperCase(),
          color: CupertinoColors.white.withValues(alpha: 0.66),
        ),
        const SizedBox(height: 5),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: titleSize,
            height: 1.06,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: CupertinoColors.white,
          ),
        ),
        if (artist.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: CupertinoColors.white.withValues(alpha: 0.74),
            ),
          ),
        ],
      ],
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 9.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
        color: color,
      ),
    );
  }
}

class _EditorialPill extends StatelessWidget {
  const _EditorialPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: CupertinoColors.black.withValues(alpha: 0.38),
        border: Border.all(color: CupertinoColors.white.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.9,
            color: CupertinoColors.white,
          ),
        ),
      ),
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color.withValues(alpha: 0.55), color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}
