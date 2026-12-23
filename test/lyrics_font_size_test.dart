/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/lyrics/lyrics_font_size.dart';

void main() {
  group('normalizeLyricsFontSize', () {
    test('defaults to the Windows 28 px baseline', () {
      expect(kDefaultLyricsFontSize, 28);
      expect(kMinLyricsFontSize, 14);
      expect(kMaxLyricsFontSize, 32);
      expect(normalizeLyricsFontSize(null), 28);
    });

    test('keeps sizes inside the 14-32 range', () {
      expect(normalizeLyricsFontSize(14), 14);
      expect(normalizeLyricsFontSize(22), 22);
      expect(normalizeLyricsFontSize(32), 32);
    });

    test('clamps sizes beyond either end of the slider', () {
      expect(normalizeLyricsFontSize(0), 14);
      expect(normalizeLyricsFontSize(9.5), 14);
      expect(normalizeLyricsFontSize(-40), 14);
      expect(normalizeLyricsFontSize(40), 32);
      expect(normalizeLyricsFontSize(999), 32);
    });

    test('rounds fractional size like the slider step of one', () {
      expect(normalizeLyricsFontSize(14.4), 14);
      expect(normalizeLyricsFontSize(14.6), 15);
      expect(normalizeLyricsFontSize(27.5), 28);
      expect(normalizeLyricsFontSize(31.6), 32);
    });

    test('falls back to default for non-finite values', () {
      expect(normalizeLyricsFontSize(double.nan), kDefaultLyricsFontSize);
      expect(normalizeLyricsFontSize(double.infinity), kDefaultLyricsFontSize);
      expect(
        normalizeLyricsFontSize(double.negativeInfinity),
        kDefaultLyricsFontSize,
      );
    });
  });

  group('lyricsFontSizeScale', () {
    test('is 1 at the 28 px default', () {
      expect(lyricsFontSizeScale(28), 1.0);
    });

    test('maps the slider ends to half and 32/28 of the base', () {
      expect(lyricsFontSizeScale(14), 0.5);
      expect(lyricsFontSizeScale(32), closeTo(32 / 28, 1e-9));
    });

    test('normalizes and clamps unsupported input first', () {
      expect(lyricsFontSizeScale(99), closeTo(32 / 28, 1e-9));
      expect(lyricsFontSizeScale(4), 0.5);
      expect(lyricsFontSizeScale(double.nan), 1.0);
      expect(lyricsFontSizeScale(26.6), closeTo(27 / 28, 1e-9));
    });
  });
}
