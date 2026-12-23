/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

/// Lyrics type-size bounds mirroring Windows `Settings.LyricsFontSize`:
/// 28 px by default, kept between 14 and 32 px (the slider's ends).
const double kDefaultLyricsFontSize = 28;
const double kMinLyricsFontSize = 14;
const double kMaxLyricsFontSize = 32;

/// Clamps a stored or picked lyric size to the supported range, rounding to a
/// whole pixel like the Windows slider's step of one.
double normalizeLyricsFontSize(num? value) {
  if (value == null) return kDefaultLyricsFontSize;
  final size = value.toDouble();
  if (!size.isFinite) return kDefaultLyricsFontSize;
  return size.clamp(kMinLyricsFontSize, kMaxLyricsFontSize).roundToDouble();
}

/// Scale factor for lyric renderers whose base style is the 28 px default.
double lyricsFontSizeScale(double size) =>
    normalizeLyricsFontSize(size) / kDefaultLyricsFontSize;
