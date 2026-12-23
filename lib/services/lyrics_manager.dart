/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:musify/services/lyrics/binimum_provider.dart';
import 'package:musify/services/lyrics/bit_chord_providers.dart';
import 'package:musify/services/lyrics/lrc_parser.dart';
import 'package:musify/services/lyrics/lrc_red_provider.dart';
import 'package:musify/services/lyrics/lyrics_models.dart';
import 'package:musify/services/lyrics/lyrics_query.dart';
import 'package:musify/services/lyrics/lyrics_settings.dart';
import 'package:musify/services/lyrics/ttml_parser.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

export 'package:musify/services/lyrics/lyrics_models.dart';
export 'package:musify/services/lyrics/lyrics_settings.dart'
    show LyricsProvider;

class _CacheEntry {
  _CacheEntry(this.value) : storedAt = DateTime.now();
  final Lyrics? value;
  final DateTime storedAt;
}

/// Fetches lyrics from several sources.
///
/// Order: LRCLIB (synced + plain, open API) first, then the plain-text
/// fallbacks lyrics.ovh, paroles.net and lyricsmania.com, which are queried
/// concurrently and consumed in priority order.
class LyricsManager {
  LyricsManager({
    http.Client? client,
    YoutubeExplode? youtube,
    List<LyricsProvider>? providers,
  }) : _client = client,
       _youtube = youtube,
       _providersOverride = providers;

  final http.Client? _client;

  /// Used only by the YouTube Subtitle provider; tests leave it null.
  final YoutubeExplode? _youtube;

  /// Test-only override; production reads the user's settings.
  final List<LyricsProvider>? _providersOverride;

  static const _timeout = Duration(seconds: 8);
  static const _userAgent =
      'FluentMusic (https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter)';
  static const _maxCacheEntries = 50;
  static const _hitTtl = Duration(hours: 6);
  static const _missTtl = Duration(minutes: 5);

  // Shared between instances: callers create a new LyricsManager per request.
  static final LinkedHashMap<String, _CacheEntry> _cache =
      LinkedHashMap<String, _CacheEntry>();

  /// Clears the in-memory cache (mainly for tests).
  static void clearCache() => _cache.clear();

  /// Backwards compatible entry point: plain text with a source credit.
  Future<String?> fetchLyrics(
    String artistName,
    String title, {
    Duration? duration,
    String? album,
    String? videoId,
  }) async {
    final lyrics = await fetchLyricsResult(
      TrackInfo(
        title: title,
        artist: artistName,
        album: album,
        duration: duration,
        videoId: videoId,
      ),
    );
    if (lyrics == null) return null;
    return addCopyright(lyrics.text, lyrics.source);
  }

  /// Full result, including timestamps when the provider supplies them.
  Future<Lyrics?> fetchLyricsResult(TrackInfo track) async {
    if (track.title.trim().isEmpty || track.artist.trim().isEmpty) {
      return null;
    }

    final variants = buildSearchVariants(track);
    if (variants.isEmpty) return null;

    final cacheKey =
        '${_cacheKey(variants.first, track.videoId)}|${_providerConfigKey()}';
    final cached = _readCache(cacheKey);
    if (cached != null) return cached.value;

    final result = await _search(variants, track);
    _writeCache(cacheKey, result);
    return result;
  }

  /// Searches the existing LRCLIB catalogue for [query].
  ///
  /// Used by the Search page's Lyrics tab. This is a read-only catalogue
  /// lookup against a provider the app already ships with; it does not add a
  /// new lyrics backend or change the player's fetch pipeline.
  Future<List<LyricsSearchResult>> searchLyrics(
    String query, {
    int limit = 24,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    try {
      final uri = Uri.https('lrclib.net', '/api/search', {'q': trimmed});
      final response = await _get(uri);
      if (response.statusCode != 200) return const [];

      final data = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (data is! List) return const [];

      final results = <LyricsSearchResult>[];
      for (final entry in data) {
        if (entry is! Map) continue;
        if (entry['instrumental'] == true) continue;

        final title = (entry['trackName'] ?? '').toString().trim();
        final artist = (entry['artistName'] ?? '').toString().trim();
        if (title.isEmpty || artist.isEmpty) continue;

        final plainRaw = entry['plainLyrics'];
        final syncedRaw = entry['syncedLyrics'];
        final plain = plainRaw is String && plainRaw.trim().isNotEmpty
            ? plainRaw.trim()
            : null;
        final parsedSynced = syncedRaw is String && syncedRaw.trim().isNotEmpty
            ? parseLrc(syncedRaw)
            : const <LyricLine>[];
        final synced = parsedSynced.isEmpty ? null : parsedSynced;
        if (plain == null && synced == null) continue;

        final albumRaw = entry['albumName'];
        final album = albumRaw?.toString().trim();
        final seconds = entry['duration'];
        results.add(
          LyricsSearchResult(
            title: title,
            artist: artist,
            album: album == null || album.isEmpty ? null : album,
            duration: seconds is num
                ? Duration(seconds: seconds.toInt())
                : null,
            plain: plain,
            synced: synced,
            source: 'lrclib.net',
          ),
        );
        if (results.length >= limit) break;
      }
      return results;
    } catch (e, st) {
      _logError('LRCLIB catalogue search failed', e, st);
      return const [];
    }
  }

  Future<Lyrics?> _search(List<TrackInfo> variants, TrackInfo track) async {
    // Providers run in the user's order. A synced result wins immediately; a
    // plain result is held until every enabled provider has had a chance to
    // return timestamps. The overall budget stops one dead host from making
    // the player wait through the whole chain.
    final providers = _providersOverride ?? enabledLyricsProviders();
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    Lyrics? firstPlain;

    for (final provider in providers) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) break;
      final providerBudget = remaining < _timeout ? remaining : _timeout;
      try {
        final lyrics = await _fetchFromProvider(
          provider,
          variants,
          track,
        ).timeout(providerBudget, onTimeout: () => null);
        if (lyrics == null || lyrics.isEmpty) continue;
        if (lyrics.isSynced) return lyrics;
        firstPlain ??= lyrics;
      } catch (e, st) {
        _logError('${provider.displayName} lookup failed', e, st);
      }
    }

    if (firstPlain != null) return firstPlain;

    // Plain-text scrapers stay as the last resort: they need no key and no
    // registry entry, but their output is never synced.
    for (final variant in variants.take(2)) {
      final pending = <Future<Lyrics?>>[
        _fetchFromLyricsOvh(variant),
        _fetchFromParolesNet(variant),
        _fetchFromLyricsMania(variant),
      ];
      for (final future in pending) {
        final lyrics = await future;
        if (lyrics != null) return lyrics;
      }
    }
    return null;
  }

  Future<Lyrics?> _fetchFromProvider(
    LyricsProvider provider,
    List<TrackInfo> variants,
    TrackInfo track,
  ) {
    switch (provider) {
      case LyricsProvider.lrcRed:
        return _tryVariants(
          variants,
          (variant) => fetchFromLrcRed(variant, client: _client),
        );
      case LyricsProvider.betterLyrics:
        return _tryVariants(
          variants,
          (variant) => fetchBetterLyrics(variant, client: _client),
          maxVariants: 6,
        );
      case LyricsProvider.betterLyricsPortato:
        return _tryVariants(
          variants,
          (variant) =>
              fetchBetterLyrics(variant, client: _client, portato: true),
          maxVariants: 6,
        );
      case LyricsProvider.youLyPlus:
        return _tryVariants(
          variants,
          (variant) => fetchYouLyPlus(variant, client: _client),
          maxVariants: 6,
        );
      case LyricsProvider.binimum:
        return _tryVariants(variants, _fetchFromBinimum, maxVariants: 6);
      case LyricsProvider.lrclib:
        return _tryVariants(variants, _fetchFromLrclib, maxVariants: 6);
      case LyricsProvider.kuGou:
        return _tryVariants(
          variants,
          (variant) => fetchKuGou(variant, client: _client),
          maxVariants: 6,
        );
      case LyricsProvider.megalobiz:
        return _tryVariants(
          variants,
          (variant) => fetchMegalobiz(variant, client: _client),
        );
      case LyricsProvider.simpMusic:
        return fetchSimpMusic(track, client: _client);
      case LyricsProvider.unison:
        return _fetchFromUnison(track);
      case LyricsProvider.youtubeSubtitle:
        return _fetchYouTubeSubtitle(track);
      case LyricsProvider.youtubeMusic:
        return fetchYouTubeMusic(track, client: _client);
    }
  }

  Future<Lyrics?> _fetchYouTubeSubtitle(TrackInfo track) async {
    final youtube = _youtube ?? YoutubeExplode();
    final shouldClose = _youtube == null;
    try {
      return await fetchYouTubeSubtitle(track, youtube);
    } finally {
      if (shouldClose) youtube.close();
    }
  }

  Future<Lyrics?> _tryVariants(
    List<TrackInfo> variants,
    Future<Lyrics?> Function(TrackInfo) fetch, {
    int maxVariants = 2,
  }) async {
    for (final variant in variants.take(maxVariants)) {
      final lyrics = await fetch(variant);
      if (lyrics != null && !lyrics.isEmpty) return lyrics;
    }
    return null;
  }

  // ----------------------------------------------------------------- Unison

  /// Looks a track up on Unison, the crowdsourced database Better Lyrics reads
  /// from.
  ///
  /// The lookup is keyed on the YouTube video id, so it needs no fuzzy
  /// matching. Unison requires attribution: the returned [Lyrics.credit] says
  /// "Lyrics from Unison" and names the submitter. See
  /// `THIRD_PARTY_NOTICES.md`.
  Future<Lyrics?> _fetchFromUnison(TrackInfo track) async {
    final videoId = track.videoId?.trim();
    if (videoId == null || videoId.isEmpty) return null;

    try {
      final uri = Uri.https('unison.betterlyrics.org', '/lyrics', {
        'v': videoId,
      });
      final response = await _get(uri);
      if (response.statusCode != 200) return null;

      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      final json = jsonDecode(body);
      if (json is! Map || json['success'] != true) return null;

      final data = json['data'];
      if (data is! Map) {
        // Accept the API envelope directly as well (used by older mirrors).
        if (json['lyrics'] is String) {
          return _parseUnisonData(json);
        }
        return null;
      }

      return _parseUnisonData(data);
    } catch (e, st) {
      _logError('Unison lookup failed', e, st);
      return null;
    }
  }

  Lyrics? _parseUnisonData(Map data) {
    final raw = (data['lyrics'] ?? '').toString();
    if (raw.trim().isEmpty) return null;

    final envelope = _tryDecodeJson(raw);
    if (envelope is Map) {
      final nested = envelope['data'];
      if (nested is Map) {
        final nestedLyrics = (nested['lyrics'] ?? '').toString().trim();
        if (nestedLyrics.isEmpty) return null;
        return Lyrics(source: 'Unison', plain: nestedLyrics);
      }
      return null;
    }

    final format = (data['format'] ?? '').toString().toLowerCase();
    final syncType = (data['syncType'] ?? '').toString().toLowerCase();

    List<LyricLine>? synced;
    if (format == 'ttml' || raw.trimLeft().startsWith('<tt')) {
      final lines = parseTtml(raw);
      if (lines.isNotEmpty) synced = lines;
    } else if (format == 'lrc' ||
        syncType == 'richsync' ||
        syncType == 'linesync') {
      final lines = parseLrc(raw);
      if (lines.isNotEmpty) synced = lines;
    }

    final plain = synced != null
        ? synced.map((line) => line.text).join('\n')
        : raw.trim();
    final submitter = data['submitter'];
    final displayName = submitter is Map
        ? (submitter['displayName'] ?? '').toString().trim()
        : '';
    final credit = displayName.isEmpty
        ? 'Lyrics from Unison'
        : 'Lyrics from Unison · submitted by $displayName';

    final lyrics = Lyrics(
      source: 'Unison',
      plain: plain.isEmpty ? null : plain,
      synced: synced,
      credit: credit,
    );
    return lyrics.isEmpty ? null : lyrics;
  }

  Object? _tryDecodeJson(String input) {
    try {
      return jsonDecode(input);
    } on FormatException {
      return null;
    }
  }

  // ------------------------------------------------------------- YouLyPlus

  Future<Lyrics?> _fetchFromYouLyPlus(TrackInfo track) async {
    const mirrors = ['lyricsplus.prjktla.my.id', 'lyricsplus.binimum.org'];

    for (final host in mirrors) {
      try {
        final queryParams = <String, String>{
          'title': track.title,
          'artist': track.artist,
        };
        if (track.album != null && track.album!.trim().isNotEmpty) {
          queryParams['album'] = track.album!;
        }
        if (track.duration != null && track.duration!.inSeconds > 0) {
          queryParams['duration'] = track.duration!.inSeconds.toString();
        }

        final uri = Uri.https(host, '/v2/lyrics/get', queryParams);
        final response = await _get(uri);
        if (response.statusCode != 200) continue;

        final body = utf8.decode(response.bodyBytes, allowMalformed: true);
        if (body.trim().isEmpty) continue;

        // Check if raw TTML was returned directly
        if (body.contains('<tt') || body.contains('<p')) {
          final lines = parseTtml(body);
          if (lines.isNotEmpty) {
            return Lyrics(
              source: 'YouLy+',
              plain: lines.map((l) => l.text).join('\n'),
              synced: lines,
            );
          }
        }

        final json = jsonDecode(body);
        if (json is Map<String, dynamic>) {
          // If JSON contains TTML string field
          if (json['ttml'] is String &&
              (json['ttml'] as String).trim().isNotEmpty) {
            final lines = parseTtml(json['ttml'] as String);
            if (lines.isNotEmpty) {
              return Lyrics(
                source: 'YouLy+',
                plain: lines.map((l) => l.text).join('\n'),
                synced: lines,
              );
            }
          }

          // If JSON contains structured lyrics array
          if (json['lyrics'] is List) {
            final rawLyrics = json['lyrics'] as List;
            final lines = <LyricLine>[];
            for (final item in rawLyrics) {
              if (item is Map) {
                final timeMs = item['time'] is num
                    ? (item['time'] as num).toInt()
                    : 0;
                final text = (item['text'] ?? '').toString().trim();
                if (text.isNotEmpty) {
                  lines.add(LyricLine(Duration(milliseconds: timeMs), text));
                }
              }
            }
            if (lines.isNotEmpty) {
              return Lyrics(
                source: 'YouLy+',
                plain: lines.map((l) => l.text).join('\n'),
                synced: lines,
              );
            }
          }
        }
      } catch (e, st) {
        _logError('YouLy+ lookup failed on $host', e, st);
      }
    }
    return null;
  }

  // ----------------------------------------------------------- BetterLyrics

  Future<Lyrics?> _fetchFromBetterLyrics(TrackInfo track) async {
    try {
      final queryParams = <String, String>{'s': track.title, 'a': track.artist};
      if (track.album != null && track.album!.trim().isNotEmpty) {
        queryParams['al'] = track.album!;
      }
      if (track.duration != null && track.duration!.inSeconds > 0) {
        queryParams['d'] = track.duration!.inSeconds.toString();
      }

      final uri = Uri.https('api.betterlyrics.org', '/getLyrics', queryParams);
      final response = await _get(uri);
      if (response.statusCode != 200) return null;

      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      final json = jsonDecode(body);
      if (json is! Map<String, dynamic>) return null;

      final ttmlRaw = json['ttml'];
      if (ttmlRaw is! String || ttmlRaw.trim().isEmpty) return null;

      final lines = parseTtml(ttmlRaw);
      if (lines.isEmpty) return null;

      return Lyrics(
        source: 'BetterLyrics',
        plain: lines.map((l) => l.text).join('\n'),
        synced: lines,
      );
    } catch (e, st) {
      _logError('BetterLyrics lookup failed', e, st);
      return null;
    }
  }

  // ------------------------------------------------------------- Binimum

  Future<Lyrics?> _fetchFromBinimum(TrackInfo track) async {
    try {
      return await fetchFromBinimum(track, client: _client);
    } catch (e, st) {
      _logError('Binimum lookup failed', e, st);
      return null;
    }
  }

  // ---------------------------------------------------------------- LRCLIB

  Future<Lyrics?> _fetchFromLrclib(TrackInfo track) async {
    try {
      final uri = Uri.https('lrclib.net', '/api/search', {
        'track_name': track.title,
        'artist_name': track.artist,
      });
      final response = await _get(uri);
      if (response.statusCode != 200) return null;

      final data = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (data is! List) return null;

      final best = selectBestLrclibMatch(data, track);
      if (best == null) return null;

      final syncedRaw = best['syncedLyrics'];
      final plainRaw = best['plainLyrics'];
      final synced = syncedRaw is String && syncedRaw.trim().isNotEmpty
          ? parseLrc(syncedRaw)
          : null;
      final plain = plainRaw is String && plainRaw.trim().isNotEmpty
          ? plainRaw
          : null;

      final lyrics = Lyrics(
        source: 'lrclib.net',
        plain: plain,
        synced: synced != null && synced.isNotEmpty ? synced : null,
      );
      return lyrics.isEmpty ? null : lyrics;
    } catch (e, st) {
      _logError('LRCLIB lookup failed', e, st);
      return null;
    }
  }

  // ------------------------------------------------------------ lyrics.ovh

  Future<Lyrics?> _fetchFromLyricsOvh(TrackInfo track) async {
    try {
      // pathSegments percent-encodes each segment, so accents and non-Latin
      // scripts are sent as-is instead of being stripped.
      final uri = Uri(
        scheme: 'https',
        host: 'api.lyrics.ovh',
        pathSegments: ['v1', track.artist, track.title],
      );
      final response = await _get(uri);
      if (response.statusCode != 200) return null;

      final json = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      ) as Map<String, dynamic>;
      final lyrics = json['lyrics'];
      if (lyrics is String && lyrics.trim().isNotEmpty) {
        return Lyrics(source: 'lyrics.ovh', plain: lyrics);
      }
    } catch (e, st) {
      _logError('lyrics.ovh lookup failed', e, st);
    }
    return null;
  }

  // ------------------------------------------------------------ paroles.net

  Future<Lyrics?> _fetchFromParolesNet(TrackInfo track) async {
    final artist = lyricsSlug(track.artist);
    final title = lyricsSlug(track.title);
    if (artist.isEmpty || title.isEmpty) return null;

    try {
      final uri = Uri.parse('https://www.paroles.net/$artist/paroles-$title');
      final response = await _get(uri);
      if (response.statusCode != 200) return null;

      final document = html_parser.parse(response.body);
      final elements = document.querySelectorAll('.song-text');
      if (elements.isEmpty) return null;

      final lines = elements.first.text.split('\n');
      if (lines.length <= 1) return null;
      lines.removeAt(0);

      final text = _removeSpaces(lines.join('\n'));
      if (text.trim().isEmpty) return null;
      return Lyrics(source: 'www.paroles.net', plain: text);
    } catch (e, st) {
      _logError('paroles.net lookup failed', e, st);
    }
    return null;
  }

  // ------------------------------------------------------------ lyricsmania

  Future<Lyrics?> _fetchFromLyricsMania(TrackInfo track) async {
    final artist = lyricsManiaSlug(track.artist);
    final title = lyricsManiaSlug(track.title);
    if (artist.isEmpty || title.isEmpty) return null;

    try {
      final uri = Uri.parse(
        'https://www.lyricsmania.com/${title}_lyrics_$artist.html',
      );
      final response = await _get(uri);
      if (response.statusCode != 200) return null;

      final document = html_parser.parse(response.body);
      final elements = document.querySelectorAll('.lyrics-body');
      if (elements.isEmpty) return null;

      final text = elements.first.text;
      if (text.trim().isEmpty) return null;
      return Lyrics(source: 'www.lyricsmania.com', plain: text);
    } catch (e, st) {
      _logError('lyricsmania lookup failed', e, st);
    }
    return null;
  }

  // --------------------------------------------------------------- helpers

  Future<http.Response> _get(Uri uri) {
    final headers = {'User-Agent': _userAgent};
    final client = _client;
    final request = client != null
        ? client.get(uri, headers: headers)
        : http.get(uri, headers: headers);
    return request.timeout(_timeout);
  }

  void _logError(String message, Object error, StackTrace stackTrace) {
    developer.log(
      message,
      name: 'LyricsManager',
      error: error,
      stackTrace: stackTrace,
    );
  }

  String _providerConfigKey() => lyricsProviderConfigSignature();

  String _cacheKey(TrackInfo t, [String? videoId]) {
    final seconds = t.duration?.inSeconds ?? 0;
    final id = (videoId ?? t.videoId)?.trim();
    final idPart = (id == null || id.isEmpty) ? '' : '|$id';
    return '${foldDiacritics(t.artist)}|${foldDiacritics(t.title)}|$seconds$idPart';
  }

  _CacheEntry? _readCache(String key) {
    final entry = _cache.remove(key);
    if (entry == null) return null;
    final ttl = entry.value == null ? _missTtl : _hitTtl;
    if (DateTime.now().difference(entry.storedAt) > ttl) return null;
    _cache[key] = entry; // re-insert: most recently used goes last
    return entry;
  }

  void _writeCache(String key, Lyrics? value) {
    _cache.remove(key);
    _cache[key] = _CacheEntry(value);
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  String _removeSpaces(String input) {
    return input.replaceAll(RegExp(' {2,}'), ' ');
  }

  String addCopyright(String input, String copyright) {
    return '$input\n\n© $copyright';
  }
}

/// Picks the LRCLIB search result that best matches [track], or null when
/// nothing is convincing. Prefers matching duration (so live/remix versions
/// are not chosen) and results that carry synced lyrics.
Map<String, dynamic>? selectBestLrclibMatch(
  List<dynamic> results,
  TrackInfo track,
) {
  final wantTitle = foldDiacritics(cleanTitle(track.title));
  final wantArtist = foldDiacritics(cleanArtist(track.artist));
  final wantSeconds = track.duration?.inSeconds;

  int textScore(String have, String want) {
    if (have.isEmpty || want.isEmpty) return 0;
    if (have == want) return 4;
    if (have.contains(want) || want.contains(have)) return 2;
    return 0;
  }

  Map<String, dynamic>? best;
  var bestScore = -1 << 30;

  for (final raw in results) {
    if (raw is! Map<String, dynamic>) continue;
    if (raw['instrumental'] == true) continue;

    final hasPlain =
        (raw['plainLyrics'] as String?)?.trim().isNotEmpty ?? false;
    final hasSynced =
        (raw['syncedLyrics'] as String?)?.trim().isNotEmpty ?? false;
    if (!hasPlain && !hasSynced) continue;

    final titleScore = textScore(
      foldDiacritics(cleanTitle((raw['trackName'] ?? '').toString())),
      wantTitle,
    );
    final artistScore = textScore(
      foldDiacritics(cleanArtist((raw['artistName'] ?? '').toString())),
      wantArtist,
    );

    var durationScore = 0;
    var durationClose = false;
    final seconds = raw['duration'];
    if (wantSeconds != null && seconds is num) {
      final diff = (seconds - wantSeconds).abs();
      if (diff <= 2) {
        durationScore = 6;
        durationClose = true;
      } else if (diff <= 5) {
        durationScore = 3;
      } else if (diff > 15) {
        durationScore = -5;
      }
    }

    // Title must at least roughly match; artist may differ in spelling if the
    // duration is an almost exact match.
    if (titleScore < 2) continue;
    if (artistScore < 2 && !durationClose) continue;

    final score =
        titleScore + artistScore + durationScore + (hasSynced ? 2 : 0);
    if (score > bestScore) {
      bestScore = score;
      best = raw;
    }
  }
  return best;
}
