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

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';

/// How much real detail the source artwork is expected to carry.
///
/// Editorial cards use this to decide whether an image may be shown full
/// bleed. A low-resolution source is never blown up into a hero; it becomes a
/// small collage panel or a typographic card instead.
enum TopPickArtworkQuality { high, medium, low }

/// Curated gradient palettes used when artwork is missing or too small.
///
/// Palettes are deterministic per seed so the same pick keeps the same
/// identity between rebuilds, while the row still varies card to card.
const List<List<Color>> _topPickPalettes = [
  [Color(0xFF2A1B5E), Color(0xFF7A2C8F), Color(0xFFE06C9F)],
  [Color(0xFF0B2447), Color(0xFF1967A8), Color(0xFF5BC0EB)],
  [Color(0xFF4A1D06), Color(0xFFB4471A), Color(0xFFF2A65A)],
  [Color(0xFF052E25), Color(0xFF0E7C5A), Color(0xFF7FD8A3)],
  [Color(0xFF330B1A), Color(0xFF8E1F3F), Color(0xFFF06C8A)],
  [Color(0xFF1C1C1E), Color(0xFF3F3F46), Color(0xFF9CA3AF)],
  [Color(0xFF25123F), Color(0xFF4B2A85), Color(0xFFB39DDB)],
  [Color(0xFF3D2C00), Color(0xFF9A6B00), Color(0xFFE8C35A)],
];

List<Color> topPickPaletteFor(String seed) {
  var hash = 0;
  for (final unit in seed.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return _topPickPalettes[hash % _topPickPalettes.length];
}

/// Two-letter monogram used by every fallback surface.
String topPickMonogram(String title, String artist) {
  final source = artist.trim().isNotEmpty ? artist.trim() : title.trim();
  if (source.isEmpty) return 'FM';
  final words = source
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .take(2);
  final letters = words
      .map((word) => String.fromCharCode(word.runes.first))
      .join();
  return letters.isEmpty ? 'FM' : letters.toUpperCase();
}

/// Builds the best URL the provider can offer, upgrading size-limited
/// thumbnail links where the host supports it.
///
/// The extra bytes matter: a `w120` thumbnail stretched into an editorial
/// card is exactly the blurry hero the redesign is trying to remove. If the
/// host cannot be upgraded, the card falls back to a designed surface instead.
String? topPickArtworkUrl(dynamic media, {int size = 1080}) {
  if (media is! Map) return null;
  String? text;
  for (final key in const ['highResImage', 'image', 'lowResImage']) {
    final value = media[key]?.toString().trim();
    if (value != null && value.isNotEmpty) {
      text = value;
      break;
    }
  }
  if (text == null) return null;

  var normalized = text;
  if (normalized.startsWith('//')) normalized = 'https:$normalized';
  if (normalized.startsWith('http://')) {
    normalized = 'https://${normalized.substring(7)}';
  }

  final uri = Uri.tryParse(normalized);
  if (uri == null || !uri.hasScheme) return normalized;

  final host = uri.host.toLowerCase();
  if (host.endsWith('googleusercontent.com') || host.endsWith('ggpht.com')) {
    if (RegExp(r'=w\d+-h\d+').hasMatch(normalized)) {
      return normalized.replaceFirst(RegExp(r'=w\d+-h\d+'), '=w$size-h$size');
    }
    if (RegExp(r'=s\d+').hasMatch(normalized)) {
      return normalized.replaceFirst(RegExp(r'=s\d+'), '=s$size');
    }
    return normalized;
  }

  if (host.endsWith('ytimg.com') || host.endsWith('youtube.com')) {
    return normalized.replaceFirstMapped(
      RegExp(
        r'/(default|mqdefault|hqdefault|sddefault|hq720)\.(jpg|jpeg|webp)(\?|$)',
        caseSensitive: false,
      ),
      (match) => '/maxresdefault.jpg${match[3] ?? ''}',
    );
  }

  return normalized;
}

/// Heuristic source-quality read used to pick a card layout.
///
/// This deliberately errs on the conservative side: a thumbnail that only
/// advertises a small size is treated as low quality even if the CDN might
/// return more, because the design should never depend on undocumented
/// resolution bumps.
TopPickArtworkQuality topPickArtworkQuality(dynamic media) {
  final resolved = topPickArtworkUrl(media);
  if (resolved == null || resolved.isEmpty) return TopPickArtworkQuality.low;

  final uri = Uri.tryParse(resolved);
  if (uri == null || !uri.hasScheme) return TopPickArtworkQuality.high;
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    return TopPickArtworkQuality.high;
  }

  // Classify the resolved URL, not the raw thumbnail link: a `=w60` /
  // `hqdefault.jpg` source that [topPickArtworkUrl] upgraded to a 1080px or
  // maxres link carries full-size artwork on CDNs that support it.
  final lower = resolved.toLowerCase();
  const lowMarkers = [
    '=w60-',
    '=w120-',
    '=w180-',
    '=w240-',
    '/default.jpg',
    '/mqdefault.jpg',
    '=s60',
    '=s120',
    '=s180',
  ];
  if (lowMarkers.any(lower.contains)) return TopPickArtworkQuality.low;

  const mediumMarkers = [
    '=w320-',
    '=w400-',
    '=w480-',
    '=w544-',
    '=s320',
    '=s400',
    '=s480',
    '=s544',
    '/hqdefault.jpg',
    '/sddefault.jpg',
  ];
  if (mediumMarkers.any(lower.contains)) return TopPickArtworkQuality.medium;

  return TopPickArtworkQuality.high;
}

/// Artwork surface shared by all editorial card variants.
class TopPickArtwork extends StatelessWidget {
  const TopPickArtwork({
    required this.media,
    required this.fallbackTitle,
    required this.fallbackArtist,
    super.key,
    this.fit = BoxFit.cover,
    this.decodeWidth,
    this.showMonogram = true,
  });

  final dynamic media;
  final String fallbackTitle;
  final String fallbackArtist;
  final BoxFit fit;
  final double? decodeWidth;
  final bool showMonogram;

  @override
  Widget build(BuildContext context) {
    final url = topPickArtworkUrl(media);
    final colors = topPickPaletteFor('$fallbackTitle|$fallbackArtist');
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = decodeWidth == null
        ? null
        : (decodeWidth! * dpr).round();

    final fallback = _TopPickArtworkFallback(
      colors: colors,
      monogram: showMonogram
          ? topPickMonogram(fallbackTitle, fallbackArtist)
          : null,
    );

    if (url == null) return fallback;

    final uri = Uri.tryParse(url);
    final isRemote =
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;

    if (!isRemote) {
      return Image.file(
        File(url),
        fit: fit,
        cacheWidth: cacheWidth,
        errorBuilder: (_, __, ___) => fallback,
      );
    }

    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      memCacheWidth: cacheWidth,
      fadeInDuration: const Duration(milliseconds: 220),
      fadeOutDuration: Duration.zero,
      placeholder: (_, __) => fallback,
      errorWidget: (_, __, ___) => fallback,
    );
  }
}

class _TopPickArtworkFallback extends StatelessWidget {
  const _TopPickArtworkFallback({required this.colors, this.monogram});

  final List<Color> colors;
  final String? monogram;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            right: -28,
            top: -20,
            child: _Orb(color: colors.last.withValues(alpha: 0.32), size: 150),
          ),
          Positioned(
            left: -36,
            bottom: -48,
            child: _Orb(color: colors.first.withValues(alpha: 0.42), size: 180),
          ),
          if (monogram != null)
            Center(
              child: Text(
                monogram!,
                style: TextStyle(
                  color: CupertinoColors.white.withValues(alpha: 0.22),
                  fontSize: 72,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -2,
                  height: 1,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Orb extends StatelessWidget {
  const _Orb({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }
}
