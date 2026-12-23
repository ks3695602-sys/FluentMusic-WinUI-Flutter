/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:flutter/cupertino.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/widgets/top_picks/featured_cards.dart';

/// Home's “Find Your Mood” shelf: the WinUI mood art as square tiles with the
/// mood name underneath, one tap to open the mood mix.
class HomeMoodsSection extends StatelessWidget {
  const HomeMoodsSection({
    required this.inset,
    required this.onMoodTap,
    super.key,
  });

  final double inset;
  final ValueChanged<MoodCard> onMoodTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final subtitleColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.5)
        : const Color(0xFF8E8E93);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    const tileSize = 108.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 20, inset, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Find Your Mood',
                style: TextStyle(
                  color: titleColor,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'One tap for the right vibe',
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: tileSize + 8 + 20 * textScale,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: inset),
            clipBehavior: Clip.none,
            itemCount: moodCards.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final mood = moodCards[index];
              return _MoodTile(
                mood: mood,
                size: tileSize,
                titleColor: titleColor,
                onTap: () => onMoodTap(mood),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MoodTile extends StatelessWidget {
  const _MoodTile({
    required this.mood,
    required this.size,
    required this.titleColor,
    required this.onTap,
  });

  final MoodCard mood;
  final double size;
  final Color titleColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Semantics(
      button: true,
      label: mood.name,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: size,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: CupertinoColors.white.withValues(alpha: 0.14),
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: CupertinoColors.black.withValues(alpha: 0.18),
                      blurRadius: 14,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.asset(
                  mood.asset,
                  fit: BoxFit.cover,
                  cacheWidth: (size * dpr).round(),
                  errorBuilder: (_, __, ___) => _MoodFallback(mood: mood),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                mood.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: titleColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoodFallback extends StatelessWidget {
  const _MoodFallback({required this.mood});

  final MoodCard mood;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2C2C2E), Color(0xFF141416)],
        ),
      ),
      child: Center(
        child: Text(
          mood.name.characters.first,
          style: TextStyle(
            color: CupertinoColors.white.withValues(alpha: 0.7),
            fontSize: 30,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
