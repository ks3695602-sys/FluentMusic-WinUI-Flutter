/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/updates/update_format.dart';

void main() {
  group('formatBytes', () {
    test('formats small and zero byte counts', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(-10), '0 B');
      expect(formatBytes(512), '512 B');
    });

    test('scales through KB, MB, GB and TB', () {
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(100 * 1024), '100 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatBytes(58785541), '56.1 MB');
      expect(formatBytes(2 * 1024 * 1024 * 1024), '2.0 GB');
      expect(formatBytes(1024 * 1024 * 1024 * 1024), '1.0 TB');
    });
  });

  group('formatDownloadSpeed', () {
    test('returns an empty label for missing or invalid speeds', () {
      expect(formatDownloadSpeed(0), '');
      expect(formatDownloadSpeed(-100), '');
      expect(formatDownloadSpeed(double.nan), '');
      expect(formatDownloadSpeed(double.infinity), '');
    });

    test('formats speeds with a per-second suffix', () {
      expect(formatDownloadSpeed(1536), '1.5 KB/s');
      expect(formatDownloadSpeed(2.5 * 1024 * 1024), '2.5 MB/s');
    });
  });

  group('parseContentRange', () {
    test('parses a full byte range with a total', () {
      final range = parseContentRange('bytes 100-199/200');

      expect(range, isNotNull);
      expect(range!.start, 100);
      expect(range.end, 199);
      expect(range.total, 200);
    });

    test('accepts a zero-based single byte range', () {
      final range = parseContentRange('bytes 0-0/1');

      expect(range!.start, 0);
      expect(range.end, 0);
      expect(range.total, 1);
    });

    test('reports an unknown total for wildcard ranges', () {
      final range = parseContentRange('bytes 100-199/*');

      expect(range!.start, 100);
      expect(range.end, 199);
      expect(range.total, isNull);
    });

    test('rejects malformed ranges', () {
      expect(parseContentRange(null), isNull);
      expect(parseContentRange(''), isNull);
      expect(parseContentRange('bytes */200'), isNull);
      expect(parseContentRange('bytes 200-100/300'), isNull);
      expect(parseContentRange('items 0-1/2'), isNull);
      expect(parseContentRange('bytes 0-1/abc'), isNull);
      expect(parseContentRange('bytes 0-1/2 extra'), isNull);
    });
  });

  group('isRetryableDownloadStatus', () {
    test('retries transient timeout, rate-limit and server failures', () {
      expect(isRetryableDownloadStatus(408), isTrue);
      expect(isRetryableDownloadStatus(429), isTrue);
      expect(isRetryableDownloadStatus(500), isTrue);
      expect(isRetryableDownloadStatus(502), isTrue);
      expect(isRetryableDownloadStatus(503), isTrue);
    });

    test('does not retry success or permanent client failures', () {
      expect(isRetryableDownloadStatus(200), isFalse);
      expect(isRetryableDownloadStatus(206), isFalse);
      expect(isRetryableDownloadStatus(400), isFalse);
      expect(isRetryableDownloadStatus(403), isFalse);
      expect(isRetryableDownloadStatus(404), isFalse);
      expect(isRetryableDownloadStatus(416), isFalse);
    });
  });

  group('APK file names', () {
    test('strips a leading v and keeps dotted versions', () {
      expect(updateVersionSlug('v1.5.9'), '1.5.9');
      expect(updateVersionSlug('V1.5.9'), '1.5.9');
      expect(updateVersionSlug(' 1.5.9 '), '1.5.9');
    });

    test('replaces unsafe characters and handles empty input', () {
      expect(updateVersionSlug('1.5.9+23'), '1.5.9_23');
      expect(updateVersionSlug('../evil'), '.._evil');
      expect(updateVersionSlug('v'), 'update');
      expect(updateVersionSlug('   '), 'update');
    });

    test('builds APK and partial file names', () {
      expect(apkFileNameForVersion('v1.5.9'), 'FluentMusic-1.5.9.apk');
      expect(apkPartFileNameForVersion('v1.5.9'), 'FluentMusic-1.5.9.apk.part');
      expect(apkFileNameForVersion('1.5.9+23'), 'FluentMusic-1.5.9_23.apk');
    });
  });
}
