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

import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/widgets/top_picks/editorial_top_pick_card.dart';
import 'package:musify/widgets/top_picks/featured_cards.dart';
import 'package:musify/widgets/top_picks/top_pick_card.dart';

/// The editorial “Top Picks for You” carousel.
///
/// WinUI editorial mixes and stations alternate with the songs picked for the
/// listener (the same `FeaturedCards.Mix` order as the Windows app), so the
/// row never reads like a plain grid of album covers. Every card uses a solid
/// surface; glass is reserved for page chrome.
class TopPicksSection extends StatelessWidget {
  const TopPicksSection({
    required this.songs,
    required this.inset,
    required this.onPlay,
    super.key,
    this.featured = featuredCards,
    this.onFeaturedTap,
    this.heading = 'Top Picks for You',
    this.maxCards = 12,
    this.topPadding = 8,
  });

  final List<dynamic> songs;
  final double inset;

  /// Called with the index inside [songs] (already capped by [maxCards]).
  final ValueChanged<int> onPlay;

  /// Editorial cards interleaved with [songs].
  final List<FeaturedCard> featured;
  final ValueChanged<FeaturedCard>? onFeaturedTap;

  final String heading;
  final int maxCards;
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    final picks = songs.take(maxCards).toList(growable: false);
    if (picks.isEmpty && featured.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final items = <({FeaturedCard? card, int? songIndex})>[];
    for (var i = 0; i < math.max(featured.length, picks.length); i++) {
      if (i < featured.length) items.add((card: featured[i], songIndex: null));
      if (i < picks.length) items.add((card: null, songIndex: i));
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 700;
        final content = constraints.maxWidth - 2 * inset;
        final target = wide
            ? (content + 14) / 3.6 - 14
            : math.min(content * 0.62, 228.0);
        final width = math.min(
          math.max(target, wide ? 190.0 : 180.0),
          wide ? 260.0 : 228.0,
        );
        // WinUI cards are 220 x 286.
        final height = width * (286 / 220);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(inset, topPadding, inset, 11),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      heading,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isDark
                            ? CupertinoColors.white
                            : const Color(0xFF1C1C1E),
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  Text(
                    'CURATED WEEKLY',
                    style: TextStyle(
                      color: isDark
                          ? CupertinoColors.white.withValues(alpha: 0.42)
                          : const Color(0xFF8E8E93),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: height,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: inset),
                clipBehavior: Clip.none,
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final card = item.card;
                  if (card != null) {
                    final onTap = onFeaturedTap;
                    return SizedBox(
                      width: width,
                      child: onTap == null
                          ? EditorialTopPickCard(card: card, onTap: () {})
                          : EditorialTopPickCard(
                              card: card,
                              onTap: () => onTap(card),
                            ),
                    );
                  }

                  final songIndex = item.songIndex!;
                  final collage = List<dynamic>.generate(
                    3,
                    (offset) => picks[(songIndex + offset) % picks.length],
                  );
                  return SizedBox(
                    width: width,
                    child: TopPickCard(
                      song: picks[songIndex],
                      index: songIndex,
                      collageSongs: collage,
                      onTap: () => onPlay(songIndex),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
