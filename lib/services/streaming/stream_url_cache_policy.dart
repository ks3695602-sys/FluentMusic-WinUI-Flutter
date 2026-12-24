/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

/// One resolved stream URL plus the metadata playback needs so a warm start
/// does not have to probe the CDN for the stream length.
class CachedStreamMetadata {
  const CachedStreamMetadata({
    required this.url,
    this.totalBytes,
    this.contentType,
    this.source = 'unknown',
    this.poTokenBound = false,
    this.signedIn = false,
  });

  final String url;
  final int? totalBytes;
  final String? contentType;

  /// Where the URL came from: `zen`, `innertube`, `signed-in`, `source`,
  /// `cobalt`, or `legacy` for entries written before this record existed.
  final String source;

  /// Whether the URL carries a video-bound PO token (`pot` query parameter).
  final bool poTokenBound;

  /// Whether the URL was minted by the signed-in player endpoint.
  final bool signedIn;

  Map<String, dynamic> toJson() => {
    'url': url,
    if (totalBytes != null) 'totalBytes': totalBytes,
    if (contentType != null) 'contentType': contentType,
    'source': source,
    if (poTokenBound) 'poTokenBound': true,
    if (signedIn) 'signedIn': true,
  };

  /// Reads both the current map format and the legacy bare-URL string.
  static CachedStreamMetadata? tryParse(dynamic value) {
    if (value is String) {
      final url = value.trim();
      return url.isEmpty
          ? null
          : CachedStreamMetadata(url: url, source: 'legacy');
    }
    if (value is Map) {
      final rawUrl = value['url'];
      if (rawUrl is! String) return null;
      final url = rawUrl.trim();
      if (url.isEmpty) return null;

      final rawBytes = value['totalBytes'];
      final totalBytes = rawBytes is num && rawBytes > 0
          ? rawBytes.toInt()
          : null;

      final rawContentType = value['contentType']?.toString().trim();
      final contentType = rawContentType == null || rawContentType.isEmpty
          ? null
          : rawContentType;

      return CachedStreamMetadata(
        url: url,
        totalBytes: totalBytes,
        contentType: contentType,
        source: value['source']?.toString() ?? 'unknown',
        poTokenBound: value['poTokenBound'] == true,
        signedIn: value['signedIn'] == true,
      );
    }
    return null;
  }
}

/// Lifetime rules for the Hive-backed stream URL cache.
///
/// googlevideo URLs carry their own expiry in an `expire` query parameter
/// (Unix seconds). Trusting that timestamp instead of probing the URL before
/// every play keeps warm playback fast; a URL that still dies is caught by the
/// player's retry path, which invalidates the cache and resolves a new one.
class StreamUrlCachePolicy {
  const StreamUrlCachePolicy._();

  /// Longest time any stream URL stays cached.
  static const Duration maxTtl = Duration(hours: 3);

  /// Lifetime for URLs without a parseable expiry (Cobalt bridges and add-on
  /// sources), which are short-lived.
  static const Duration opaqueTtl = Duration(minutes: 45);

  /// Lifetime for URLs resolved through the signed-in player endpoint; they
  /// are tied to an account session.
  static const Duration signedInTtl = Duration(hours: 1);

  /// Safety margin before a URL's own `expire` timestamp.
  static const Duration expiryMargin = Duration(minutes: 5);

  /// Wider margin for PO-token-bound URLs, whose token can be rejected before
  /// the URL's raw expiry.
  static const Duration poTokenExpiryMargin = Duration(minutes: 10);

  /// Whether [url] carries a video-bound `pot` PO token query parameter.
  static bool isPoTokenBound(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final pot = uri.queryParameters['pot'];
    return pot != null && pot.isNotEmpty;
  }

  /// Expiry encoded in [url], or null when the URL does not expose one.
  ///
  /// Only googlevideo URLs are trusted: other hosts may use `expire` for
  /// their own purposes.
  static DateTime? expiryOf(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.host.endsWith('googlevideo.com')) return null;
    final raw = uri.queryParameters['expire'];
    if (raw == null) return null;
    final seconds = int.tryParse(raw);
    if (seconds == null || seconds <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  }

  /// Whether a cached entry is still worth handing to the player.
  static bool isUsable({
    required String url,
    DateTime? cachedAt,
    required DateTime now,
    bool poTokenBound = false,
    bool signedIn = false,
  }) {
    if (url.isEmpty) return false;

    if (cachedAt != null && now.difference(cachedAt) > maxTtl) {
      return false;
    }

    final expiry = expiryOf(url);
    if (expiry != null) {
      final margin = (poTokenBound || isPoTokenBound(url))
          ? poTokenExpiryMargin
          : expiryMargin;
      return expiry.difference(now) > margin;
    }

    if (cachedAt == null) return false;
    final ttl = signedIn ? signedInTtl : opaqueTtl;
    return now.difference(cachedAt) < ttl;
  }

  /// Cache lifetime an entry for [url] has at [now], capped at [maxTtl].
  static Duration ttlFor({
    required String url,
    required DateTime now,
    bool poTokenBound = false,
    bool signedIn = false,
  }) {
    final expiry = expiryOf(url);
    if (expiry != null) {
      final margin = (poTokenBound || isPoTokenBound(url))
          ? poTokenExpiryMargin
          : expiryMargin;
      final remaining = expiry.difference(now) - margin;
      if (remaining <= Duration.zero) return Duration.zero;
      return remaining > maxTtl ? maxTtl : remaining;
    }
    return signedIn ? signedInTtl : opaqueTtl;
  }
}
