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

import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/widgets/top_picks/top_pick_card.dart';

/// The editorial “Top Picks for You” carousel.
///
/// Cards are deliberately taller than the standard cover shelf and switch
/// between hero, collage and typographic layouts. Every card uses a solid
/// surface; glass is reserved for page chrome.
class TopPicksSection extends StatelessWidget {
  const TopPicksSection({
    required this.songs,
    required this.inset,
    required this.onPlay,
    super.key,
    this.heading = 'Top Picks for You',
    this.maxCards = 12,
    this.topPadding = 8,
  });

  final List<dynamic> songs;
  final double inset;

  /// Called with the index inside [songs] (already capped by [maxCards]).
  final ValueChanged<int> onPlay;
  final String heading;
  final int maxCards;
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    final picks = songs.take(maxCards).toList(growable: false);
    if (picks.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 700;
        final content = constraints.maxWidth - 2 * inset;
        final target = wide
            ? (content + 14) / 3.35 - 14
            : math.min(content * 0.76, 300.0);
        final width = math.min(
          math.max(target, wide ? 220.0 : 210.0),
          wide ? 340.0 : 300.0,
        );
        final height = width * 1.24;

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
                itemCount: picks.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final collage = List<dynamic>.generate(
                    3,
                    (offset) => picks[(index + offset) % picks.length],
                  );
                  return SizedBox(
                    width: width,
                    child: TopPickCard(
                      song: picks[index],
                      index: index,
                      collageSongs: collage,
                      onTap: () => onPlay(index),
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
