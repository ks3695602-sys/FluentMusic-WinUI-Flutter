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
 */

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:musify/services/lyrics/lrc_parser.dart';
import 'package:musify/services/lyrics/lyrics_models.dart';
import 'package:musify/services/lyrics/lyrics_query.dart';
import 'package:musify/services/lyrics/ttml_parser.dart';

const _userAgent =
    'FluentMusic (https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter)';
final _isrcPattern = RegExp(r'^[A-Z0-9]{12}$');

/// Fetches word-synced TTML or line-synced LRC from lrc.red, keyed by ISRC.
///
/// lrc.red has no API key. Deezer's public catalogue resolves the recording's
/// ISRC from title, artist and duration, ranked so a cover or live cut does
/// not win over the real song. This is the same flow as the Windows app's
/// `LyricsClient.LrcRed`.
Future<Lyrics?> fetchFromLrcRed(
  TrackInfo track, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final title = track.title.trim();
  final artist = track.artist.trim();
  if (title.isEmpty || artist.isEmpty) return null;

  final httpClient = client ?? http.Client();
  final shouldClose = client == null;
  try {
    final isrcs = await _resolveIsrcs(track, httpClient, timeout);
    for (final isrc in isrcs) {
      final ttml = await _getText(
        httpClient,
        Uri.https('lrc.red', '/s/$isrc.ttml'),
        timeout,
      );
      if (ttml != null) {
        final body = ttml.trim();
        if (body.contains('<')) {
          final lines = parseTtml(body);
          if (lines.isNotEmpty) {
            return Lyrics(
              source: 'lrc.red',
              plain: lines.map((line) => line.text).join('\n'),
              synced: lines,
            );
          }
        }
      }

      final lrc = await _getText(
        httpClient,
        Uri.https('lrc.red', '/s/$isrc.lrc'),
        timeout,
      );
      if (lrc != null && lrc.trim().isNotEmpty) {
        final lines = parseLrc(lrc);
        if (lines.isNotEmpty) {
          return Lyrics(
            source: 'lrc.red',
            plain: lines.map((line) => line.text).join('\n'),
            synced: lines,
          );
        }
      }
    }
    return null;
  } finally {
    if (shouldClose) httpClient.close();
  }
}

/// The recording's ISRC from Deezer's public search, ranked by title, artist
/// and duration so a cover or live cut does not win over the real song.
Future<List<String>> _resolveIsrcs(
  TrackInfo track,
  http.Client client,
  Duration timeout,
) async {
  final artist = track.artist.replaceAll('"', ' ').trim();
  final title = track.title.replaceAll('"', ' ').trim();
  final searchUri = Uri.https('api.deezer.com', '/search', {
    'q': 'artist:"$artist" track:"$title"',
    'limit': '5',
  });
  final searchBody = await _getText(client, searchUri, timeout);
  if (searchBody == null) return const [];

  final decoded = _decodeJson(searchBody);
  if (decoded is! Map) return const [];
  final data = decoded['data'];
  if (data is! List) return const [];

  final ranked = <({int id, double score})>[];
  for (final raw in data) {
    if (raw is! Map) continue;
    final id = _readInt(raw['id']);
    if (id == null) continue;
    final artistRaw = raw['artist'];
    final artistName = artistRaw is Map ? artistRaw['name'] : null;
    final duration = raw['duration'] is num
        ? (raw['duration'] as num).toDouble()
        : null;
    final score = _isrcMatchScore(
      track,
      raw['title']?.toString(),
      artistName?.toString(),
      duration,
    );
    if (score > 0) ranked.add((id: id, score: score));
  }
  ranked.sort((a, b) => b.score.compareTo(a.score));

  final isrcs = <String>[];
  for (final candidate in ranked.take(2)) {
    final trackBody = await _getText(
      client,
      Uri.https('api.deezer.com', '/track/${candidate.id}'),
      timeout,
    );
    if (trackBody == null) continue;
    final trackJson = _decodeJson(trackBody);
    if (trackJson is! Map) continue;
    final isrc = (trackJson['isrc'] ?? '').toString().trim().toUpperCase();
    if (_isrcPattern.hasMatch(isrc) && !isrcs.contains(isrc)) {
      isrcs.add(isrc);
    }
  }
  return isrcs;
}

double _isrcMatchScore(
  TrackInfo track,
  String? title,
  String? artist,
  double? duration,
) {
  String norm(String? value) =>
      foldDiacritics(value ?? '')
          .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

  final wantTitle = norm(track.title);
  final gotTitle = norm(title);
  var score = wantTitle.isNotEmpty && wantTitle == gotTitle
      ? 20.0
      : wantTitle.isNotEmpty &&
            gotTitle.isNotEmpty &&
            (gotTitle.contains(wantTitle) || wantTitle.contains(gotTitle))
      ? 8.0
      : -15.0;

  final wantArtist = norm(track.artist);
  final gotArtist = norm(artist);
  if (wantArtist.isNotEmpty && gotArtist.isNotEmpty) {
    final a = wantArtist.split(' ').where((part) => part.isNotEmpty).toSet();
    final b = gotArtist.split(' ').where((part) => part.isNotEmpty).toSet();
    score += a.intersection(b).isNotEmpty ? 6 : -10;
  }

  final wantedSeconds = (track.duration?.inMilliseconds ?? 0) / 1000;
  if (duration != null && duration > 0 && wantedSeconds > 0) {
    final gap = (duration - wantedSeconds).abs();
    if (gap <= 2) {
      score += 10;
    } else if (gap <= 5) {
      score += 4;
    } else if (gap > 15) {
      score -= 25;
    }
  }
  return score;
}

Future<String?> _getText(http.Client client, Uri uri, Duration timeout) async {
  try {
    final response = await client
        .get(uri, headers: {'User-Agent': _userAgent})
        .timeout(timeout);
    if (response.statusCode != 200) return null;
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  } catch (_) {
    return null;
  }
}

int? _readInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

Object? _decodeJson(String body) {
  try {
    return jsonDecode(body);
  } on FormatException {
    return null;
  }
}
