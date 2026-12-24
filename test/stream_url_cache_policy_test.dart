/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/streaming/stream_url_cache_policy.dart';

void main() {
  final now = DateTime.utc(2026, 12, 23, 12);

  String googleUrl({int? expireSeconds, String? pot, String client = 'IOS'}) {
    final query = <String, String>{
      'c': client,
      if (expireSeconds != null) 'expire': '$expireSeconds',
      if (pot != null) 'pot': pot,
    };
    return Uri(
      scheme: 'https',
      host: 'rr1---sn-abc.googlevideo.com',
      path: '/videoplayback',
      queryParameters: query,
    ).toString();
  }

  group('CachedStreamMetadata', () {
    test('round-trips every field through JSON', () {
      const entry = CachedStreamMetadata(
        url: 'https://rr1---sn-abc.googlevideo.com/videoplayback?id=1',
        totalBytes: 4123456,
        contentType: 'audio/mp4',
        source: 'zen',
        poTokenBound: true,
        signedIn: true,
      );

      final parsed = CachedStreamMetadata.tryParse(entry.toJson());
      expect(parsed, isNotNull);
      expect(parsed!.url, entry.url);
      expect(parsed.totalBytes, 4123456);
      expect(parsed.contentType, 'audio/mp4');
      expect(parsed.source, 'zen');
      expect(parsed.poTokenBound, isTrue);
      expect(parsed.signedIn, isTrue);
    });

    test('omits unknown optional fields on write', () {
      const entry = CachedStreamMetadata(url: 'https://example.com/a.mp3');
      expect(entry.toJson(), {
        'url': 'https://example.com/a.mp3',
        'source': 'unknown',
      });
    });

    test('reads the legacy bare-URL format', () {
      final parsed = CachedStreamMetadata.tryParse(
        'https://rr1---sn-abc.googlevideo.com/videoplayback?id=1',
      );
      expect(parsed, isNotNull);
      expect(parsed!.url, contains('googlevideo.com'));
      expect(parsed.source, 'legacy');
      expect(parsed.totalBytes, isNull);
      expect(parsed.contentType, isNull);
      expect(parsed.poTokenBound, isFalse);
      expect(parsed.signedIn, isFalse);
    });

    test('rejects empty strings, malformed maps and non-string urls', () {
      expect(CachedStreamMetadata.tryParse(''), isNull);
      expect(CachedStreamMetadata.tryParse('   '), isNull);
      expect(CachedStreamMetadata.tryParse({'source': 'zen'}), isNull);
      expect(CachedStreamMetadata.tryParse({'url': ''}), isNull);
      expect(CachedStreamMetadata.tryParse({'url': 42}), isNull);
      expect(CachedStreamMetadata.tryParse(42), isNull);
      expect(CachedStreamMetadata.tryParse(null), isNull);
      expect(CachedStreamMetadata.tryParse(<String>[]), isNull);
    });

    test('ignores invalid byte counts and blank content types', () {
      final parsed = CachedStreamMetadata.tryParse({
        'url': 'https://example.com/a',
        'totalBytes': -5,
        'contentType': '  ',
      });
      expect(parsed, isNotNull);
      expect(parsed!.totalBytes, isNull);
      expect(parsed.contentType, isNull);
      expect(parsed.source, 'unknown');
    });
  });

  group('StreamUrlCachePolicy.expiryOf', () {
    test('parses the expire timestamp of a googlevideo URL', () {
      final expirySeconds =
          now.add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
      final url = googleUrl(expireSeconds: expirySeconds);
      expect(
        StreamUrlCachePolicy.expiryOf(url),
        DateTime.fromMillisecondsSinceEpoch(expirySeconds * 1000, isUtc: true),
      );
    });

    test('ignores expire parameters on other hosts', () {
      final expirySeconds =
          now.add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
      expect(
        StreamUrlCachePolicy.expiryOf(
          'https://api.example.com/audio?expire=$expirySeconds',
        ),
        isNull,
      );
    });

    test(
      'returns null for missing, malformed and non-positive expire values',
      () {
        expect(StreamUrlCachePolicy.expiryOf(googleUrl()), isNull);
        expect(
          StreamUrlCachePolicy.expiryOf(googleUrl(expireSeconds: 0)),
          isNull,
        );
        expect(
          StreamUrlCachePolicy.expiryOf(
            'https://rr1---sn-abc.googlevideo.com/videoplayback?expire=abc',
          ),
          isNull,
        );
        expect(StreamUrlCachePolicy.expiryOf('not a url'), isNull);
      },
    );
  });

  group('StreamUrlCachePolicy.isPoTokenBound', () {
    test('detects a non-empty pot query parameter', () {
      expect(
        StreamUrlCachePolicy.isPoTokenBound(googleUrl(pot: 'abc123')),
        isTrue,
      );
      expect(StreamUrlCachePolicy.isPoTokenBound(googleUrl(pot: '')), isFalse);
      expect(StreamUrlCachePolicy.isPoTokenBound(googleUrl()), isFalse);
      expect(StreamUrlCachePolicy.isPoTokenBound('not a url'), isFalse);
    });
  });

  group('StreamUrlCachePolicy.isUsable', () {
    test('accepts a googlevideo URL with a comfortable expiry window', () {
      final url = googleUrl(
        expireSeconds:
            now.add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000,
      );
      expect(StreamUrlCachePolicy.isUsable(url: url, now: now), isTrue);
    });

    test('rejects a URL inside the expiry safety margin', () {
      final url = googleUrl(
        expireSeconds:
            now.add(const Duration(minutes: 3)).millisecondsSinceEpoch ~/ 1000,
      );
      expect(StreamUrlCachePolicy.isUsable(url: url, now: now), isFalse);
    });

    test('uses a wider margin for PO-token-bound URLs', () {
      final expiry =
          now.add(const Duration(minutes: 7)).millisecondsSinceEpoch ~/ 1000;
      final plain = googleUrl(expireSeconds: expiry);
      expect(StreamUrlCachePolicy.isUsable(url: plain, now: now), isTrue);

      final withPot = googleUrl(expireSeconds: expiry, pot: 'token');
      expect(StreamUrlCachePolicy.isUsable(url: withPot, now: now), isFalse);

      final flagged = googleUrl(expireSeconds: expiry);
      expect(
        StreamUrlCachePolicy.isUsable(
          url: flagged,
          now: now,
          poTokenBound: true,
        ),
        isFalse,
      );
    });

    test('rejects an expired googlevideo URL', () {
      final url = googleUrl(
        expireSeconds:
            now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch ~/
            1000,
      );
      expect(StreamUrlCachePolicy.isUsable(url: url, now: now), isFalse);
    });

    test('caps any entry at the maximum cache lifetime', () {
      final url = googleUrl(
        expireSeconds:
            now.add(const Duration(hours: 8)).millisecondsSinceEpoch ~/ 1000,
      );
      expect(
        StreamUrlCachePolicy.isUsable(
          url: url,
          cachedAt: now.subtract(const Duration(hours: 3, minutes: 1)),
          now: now,
        ),
        isFalse,
      );
      expect(
        StreamUrlCachePolicy.isUsable(
          url: url,
          cachedAt: now.subtract(const Duration(hours: 2, minutes: 59)),
          now: now,
        ),
        isTrue,
      );
    });

    test('applies the opaque TTL to non-google hosts', () {
      const url = 'https://api.example.com/audio/1.mp3';
      expect(
        StreamUrlCachePolicy.isUsable(
          url: url,
          cachedAt: now.subtract(const Duration(minutes: 30)),
          now: now,
        ),
        isTrue,
      );
      expect(
        StreamUrlCachePolicy.isUsable(
          url: url,
          cachedAt: now.subtract(const Duration(minutes: 50)),
          now: now,
        ),
        isFalse,
      );
      expect(StreamUrlCachePolicy.isUsable(url: url, now: now), isFalse);
    });

    test('gives signed-in opaque URLs a shorter account-session TTL', () {
      const url = 'https://api.example.com/audio/1.mp3';
      expect(
        StreamUrlCachePolicy.isUsable(
          url: url,
          cachedAt: now.subtract(const Duration(minutes: 50)),
          now: now,
          signedIn: true,
        ),
        isTrue,
      );
      expect(
        StreamUrlCachePolicy.isUsable(
          url: url,
          cachedAt: now.subtract(const Duration(minutes: 70)),
          now: now,
          signedIn: true,
        ),
        isFalse,
      );
    });

    test('rejects empty URLs', () {
      expect(StreamUrlCachePolicy.isUsable(url: '', now: now), isFalse);
    });
  });

  group('StreamUrlCachePolicy.ttlFor', () {
    test('derives lifetime from the URL expiry minus the margin', () {
      final url = googleUrl(
        expireSeconds:
            now.add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000,
      );
      expect(
        StreamUrlCachePolicy.ttlFor(url: url, now: now),
        const Duration(minutes: 55),
      );
    });

    test('uses the wider margin for PO-token-bound URLs', () {
      final expiry =
          now.add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
      expect(
        StreamUrlCachePolicy.ttlFor(
          url: googleUrl(expireSeconds: expiry, pot: 'token'),
          now: now,
        ),
        const Duration(minutes: 50),
      );
    });

    test('caps at maxTtl and returns zero once expired', () {
      final longLived = googleUrl(
        expireSeconds:
            now.add(const Duration(hours: 10)).millisecondsSinceEpoch ~/ 1000,
      );
      expect(
        StreamUrlCachePolicy.ttlFor(url: longLived, now: now),
        StreamUrlCachePolicy.maxTtl,
      );

      final expiring = googleUrl(
        expireSeconds:
            now.add(const Duration(minutes: 2)).millisecondsSinceEpoch ~/ 1000,
      );
      expect(
        StreamUrlCachePolicy.ttlFor(url: expiring, now: now),
        Duration.zero,
      );
    });

    test('falls back to opaque and signed-in lifetimes', () {
      const url = 'https://api.example.com/audio/1.mp3';
      expect(
        StreamUrlCachePolicy.ttlFor(url: url, now: now),
        StreamUrlCachePolicy.opaqueTtl,
      );
      expect(
        StreamUrlCachePolicy.ttlFor(url: url, now: now, signedIn: true),
        StreamUrlCachePolicy.signedInTtl,
      );
    });
  });
}
