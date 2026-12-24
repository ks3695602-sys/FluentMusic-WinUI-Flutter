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

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:hive/hive.dart';
import 'package:musify/constants/clients.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/services/artist_service.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/lyrics/lyrics_settings.dart';
import 'package:musify/services/lyrics_manager.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/proxy_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/sources/jiosaavn_source.dart';
import 'package:musify/services/sources/music_source.dart';
import 'package:musify/services/sources/spotify_source.dart';
import 'package:musify/services/stream_fallback.dart';
import 'package:musify/services/streaming/hedged_race.dart';
import 'package:musify/services/streaming/stream_url_cache_policy.dart';
import 'package:musify/services/streaming/zen_stream_resolver.dart';
import 'package:musify/services/ytmusic_playback_service.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/utilities/map_utils.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

List globalSongs = [];

ValueNotifier<List> userLikedSongsList = ValueNotifier<List>(
  Hive.box('user').get('likedSongs', defaultValue: []),
);

ValueNotifier<List<String>> userLikedRadioStations =
    ValueNotifier<List<String>>(
      List<String>.from(
        Hive.box('user').get('likedRadioStations', defaultValue: []),
      ),
    );

ValueNotifier<List> userRecentlyPlayed = ValueNotifier<List>(
  Hive.box('user').get('recentlyPlayedSongs', defaultValue: []),
);
ValueNotifier<List> userOfflineSongs = ValueNotifier<List>(
  Hive.box('userNoBackup').get('offlineSongs', defaultValue: []),
);

Set<String> _createSongIdCache(ValueNotifier<List> source) {
  final cache = _songIds(source.value);

  source.addListener(() {
    cache
      ..clear()
      ..addAll(_songIds(source.value));
  });

  return cache;
}

Set<String> _songIds(Iterable songs) =>
    songs.whereType<Map>().map(songYtid).whereType<String>().toSet();

final _cachedLikedSongIds = _createSongIdCache(userLikedSongsList);
final _cachedOfflineSongIds = _createSongIdCache(userOfflineSongs);

var _songLikeUpdateToken = 0;
final _latestSongLikeUpdateTokens = <String, int>{};

final lyrics = ValueNotifier<String?>(null);
String? lastFetchedLyrics;

void reloadSongLibraryStateFromStorage() {
  final userBox = Hive.box('user');
  userLikedSongsList.value = List.from(
    userBox.get('likedSongs', defaultValue: []),
  );
  userRecentlyPlayed.value = List.from(
    userBox.get('recentlyPlayedSongs', defaultValue: []),
  );
}

// Timeouts and durations used across manifest fetching and stream resolution.
// A healthy ladder resolves in a few seconds; twenty seconds is long enough
// for a slow client without letting a dead video stall the queue for most of
// a minute before the next track starts.
const Duration _manifestTimeout = Duration(seconds: 20);

/// How long the signed-in resolver gets alone before the anonymous resolver is
/// hedged in beside it. When the signed-in path answers first it still wins;
/// when it is slow or unavailable the anonymous path takes over.
const Duration _signedInHedgeDelay = Duration(milliseconds: 400);

/// Ceiling for the whole signed-in/anonymous URL race.
const Duration _streamResolveBudget = Duration(seconds: 30);

/// Ceiling for the post-YouTube fallback race (add-on sources vs Cobalt).
const Duration _fallbackRaceBudget = Duration(seconds: 15);

/// Fetches a stream manifest for a song, honoring proxy settings, and logs
/// how long the resolve took so a slow start can be traced to the lookup.
Future<StreamManifest?> _fetchStreamManifest(String songId) async {
  final watch = Stopwatch()..start();
  try {
    return await _fetchStreamManifestUnmeasured(songId);
  } finally {
    logger.log(
      'stream timing: manifest for $songId took ${watch.elapsedMilliseconds}ms',
    );
  }
}

Future<StreamManifest?> _fetchStreamManifestUnmeasured(String songId) async {
  if (useProxy.value) {
    return ProxyManager().getSongManifest(songId).timeout(_manifestTimeout);
  }

  try {
    return await getManifestWithFallback(
      ytClient,
      songId,
      timeout: _manifestTimeout,
    );
  } on Exception catch (error, stackTrace) {
    logger.log(
      'Direct stream lookup failed for $songId; trying proxy fallback',
      error: error,
      stackTrace: stackTrace,
    );
    final manifest = await ProxyManager()
        .getSongManifestViaProxy(songId)
        .timeout(_manifestTimeout);
    if (manifest != null) return manifest;
    Error.throwWithStackTrace(error, stackTrace);
  }
}

DateTime? _asCacheDate(dynamic value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

/// Returns a cached stream entry if present and still worth handing to the
/// player.
///
/// googlevideo URLs carry their own expiry, so validity is judged from the URL
/// and the entry's write time instead of probing the CDN before every play. A
/// URL that still dies is caught by the player's retry path, which invalidates
/// this entry and resolves a fresh one.
Future<CachedStreamMetadata?> _getCachedStreamMetadata(
  String songId,
  String cacheKey,
) async {
  final cached = await getData(
    'cache',
    cacheKey,
    cachingDuration: StreamUrlCachePolicy.maxTtl,
  );
  if (cached == null) return null;

  final metadata = CachedStreamMetadata.tryParse(cached);
  if (metadata == null) {
    await deleteData('cache', cacheKey);
    await deleteData('cache', '${cacheKey}_date');
    return null;
  }

  final cacheBox = await Hive.openBox('cache');
  final cachedAt = _asCacheDate(cacheBox.get('${cacheKey}_date'));
  final now = DateTime.now();

  if (!StreamUrlCachePolicy.isUsable(
    url: metadata.url,
    cachedAt: cachedAt,
    now: now,
    poTokenBound: metadata.poTokenBound,
    signedIn: metadata.signedIn,
  )) {
    await deleteData('cache', cacheKey);
    await deleteData('cache', '${cacheKey}_date');
    return null;
  }

  _rememberCachedStreamMetadata(songId, metadata, cachedAt: cachedAt ?? now);
  return metadata;
}

Future<List> fetchSongsList(String searchQuery) async {
  try {
    // 1. Prioritize YouTube Music dedicated official "Songs" shelf for clean metadata and 100% lyric hit rate
    try {
      final musicSongs = await ytMusicClient.music.searchSongs(
        searchQuery,
        limit: 25,
      );
      if (musicSongs.isNotEmpty) {
        final songsList = musicSongs
            .map((video) => returnSongLayout(0, video))
            .toList();
        return songsList;
      }
    } catch (e) {
      logger.log(
        'YT Music searchSongs failed, falling back to general search: $e',
      );
    }

    // 2. Fallback to general YouTube video search if official shelf is empty
    final List<Video> searchResults = await ytClient.search.search(searchQuery);
    final songsList = searchResults
        .map((video) => returnSongLayout(0, video))
        .toList();

    return songsList;
  } catch (e, stackTrace) {
    logger.log('Error in fetchSongsList', error: e, stackTrace: stackTrace);
    return [];
  }
}

/// Fetches music videos (wide 16:9 clips) for the Videos tab.
///
/// This deliberately skips the YouTube Music "Songs" shelf used by
/// [fetchSongsList]: those rows are audio-first and their artwork is a square
/// cover, which looks wrong in a video card. A video-filtered general search
/// returns real clips with wide thumbnails and durations.
Future<List> fetchMusicVideos(String searchQuery) async {
  try {
    final results = await ytClient.search.search(searchQuery);
    return results.map((video) => returnSongLayout(0, video)).toList();
  } catch (e, stackTrace) {
    logger.log('Error in fetchMusicVideos', error: e, stackTrace: stackTrace);
    return [];
  }
}

/// Searches YouTube itself for videos, independent of any music query.
///
/// Used by the Search page's Videos tab, where the listener explicitly asks
/// for clips rather than songs. The filter is set explicitly so a future
/// change to the client's default cannot silently turn this into an audio
/// search.
Future<List> searchYouTubeVideos(String searchQuery) async {
  try {
    final results = await ytClient.search.search(
      searchQuery,
      // Explicit, even though the client currently defaults to video: this
      // tab must never silently become an audio search.
      // ignore: avoid_redundant_argument_values
      filter: TypeFilters.video,
    );
    return results.map((video) => returnSongLayout(0, video)).toList();
  } catch (e, stackTrace) {
    logger.log(
      'Error in searchYouTubeVideos',
      error: e,
      stackTrace: stackTrace,
    );
    return [];
  }
}

/// Searches for a music video that matches the given song metadata.
///
/// Returns the best matching video, or null if no suitable match is found.
/// Matching is based on title, artist, and duration similarity.
/// The function prioritizes official music videos from verified channels.
Future<Map<String, dynamic>?> findMatchingVideo({
  required String title,
  required String artist,
  int? durationSeconds,
  String? excludeVideoId,
}) async {
  try {
    // Build a search query focused on finding the official music video
    // A plain video search is the default filter and already targets clips.
    final query = '$title $artist official music video';
    final results = await ytClient.search.search(query);

    final candidates = <Map<String, dynamic>>[];
    for (final video in results) {
      final videoId = video.id.toString();
      if (excludeVideoId != null && videoId == excludeVideoId) continue;

      final videoTitle = video.title.toLowerCase();
      final videoAuthor = video.author.toLowerCase();
      final searchTitle = title.toLowerCase();
      final searchArtist = artist.toLowerCase();

      // Calculate match score
      var score = 0;

      // Title match (exact or partial)
      if (videoTitle.contains(searchTitle)) {
        score += 30;
      } else if (searchTitle.split(' ').any(videoTitle.contains)) {
        score += 15;
      }

      // Artist match (check both title and author)
      if (videoTitle.contains(searchArtist) ||
          videoAuthor.contains(searchArtist)) {
        score += 25;
      } else if (searchArtist
          .split(' ')
          .any(
            (word) => videoTitle.contains(word) || videoAuthor.contains(word),
          )) {
        score += 10;
      }

      // Duration match (within 10 seconds)
      if (durationSeconds != null && video.duration != null) {
        final diff = (video.duration!.inSeconds - durationSeconds).abs();
        if (diff <= 5)
          score += 20;
        else if (diff <= 10)
          score += 10;
        else if (diff <= 30)
          score += 5;
      }

      // Official channel indicators
      if (videoAuthor.contains('official') ||
          videoAuthor.contains('music') ||
          videoAuthor.contains('vevo') ||
          videoTitle.contains('official') ||
          videoTitle.contains('music video')) {
        score += 15;
      }

      // Penalize live/cover/remix/lyric videos unless explicitly searching for them
      if (videoTitle.contains('live') ||
          videoTitle.contains('cover') ||
          videoTitle.contains('remix') ||
          videoTitle.contains('lyric') ||
          videoTitle.contains('audio') ||
          videoTitle.contains('instrumental')) {
        score -= 15;
      }

      if (score > 20) {
        candidates.add({'video': video, 'score': score});
      }
    }

    if (candidates.isEmpty) return null;

    // Sort by score descending
    candidates.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));

    final best = candidates.first;
    final video = best['video'] as Video;
    return returnSongLayout(0, video);
  } catch (e, stackTrace) {
    logger.log(
      'Error finding matching video',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}

/// Fetches a list of related songs for the given YouTube video ID.
Future<List<Map<String, dynamic>>> getRelatedSongsList(
  String songYtId, {
  int limit = 15,
}) async {
  try {
    final song = await ytClient.videos.get(songYtId);
    final related = await ytClient.videos.getRelatedVideos(song) ?? [];
    final list = <Map<String, dynamic>>[];
    for (var i = 0; i < related.length && list.length < limit; i++) {
      final s = returnSongLayout(list.length, related[i]);
      if (s['ytid'] != null && s['ytid'] != songYtId) {
        list.add(Map<String, dynamic>.from(s));
      }
    }
    return list;
  } catch (e, st) {
    logger.log(
      'Error fetching related songs list for $songYtId',
      error: e,
      stackTrace: st,
    );
    return [];
  }
}

Future<List> getRecommendedSongs() async {
  try {
    if (externalRecommendations.value && userRecentlyPlayed.value.isNotEmpty) {
      return await _getRecommendationsFromRecentlyPlayed();
    } else {
      return await _getRecommendationsFromMixedSources();
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error in getRecommendedSongs',
      error: e,
      stackTrace: stackTrace,
    );
    return [];
  }
}

Future<List> _getRecommendationsFromRecentlyPlayed() async {
  final recent = (List.from(
    userRecentlyPlayed.value,
  )..shuffle()).take(5).toList();

  return _getRecommendationsFromSeedSongs(recent);
}

/// Expands seed songs into related videos and ranks them for home and playlist recommendations.
Future<List> _getRecommendationsFromSeedSongs(List seedSongs) async {
  final seeds = seedSongs
      .whereType<Map>()
      .where((song) => (song['ytid']?.toString() ?? '').isNotEmpty)
      .toList();
  if (seeds.isEmpty) return [];

  final scores = <String, double>{};
  final songMap = <String, Map>{};

  final futures = seeds.asMap().entries.map((entry) async {
    final seedIndex = entry.key;
    final songData = entry.value;
    try {
      final song = await ytClient.videos.get(songData['ytid']);
      final related = await ytClient.videos.getRelatedVideos(song) ?? [];
      for (var i = 0; i < related.length && i < 8; i++) {
        final s = returnSongLayout(0, related[i]);
        final id = s['ytid'];
        final positionWeight = 1.0 - (i / 8);
        final recencyWeight = 1.0 - (seedIndex / seeds.length);
        scores[id] = (scores[id] ?? 0) + positionWeight * recencyWeight;
        songMap[id] = s;
      }
    } catch (e, st) {
      logger.log(
        'related videos error for ${songData['ytid']}',
        error: e,
        stackTrace: st,
      );
    }
  }).toList();

  await Future.wait(futures);

  final sorted = scores.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return sorted.take(15).map((e) => songMap[e.key]!).toList();
}

/// Number of playlist tracks used to seed recommendations while keeping network cost bounded.
const _playlistRecommendationSeedCount = 5;

/// In-memory recommendations cache keyed by playlist ytid and cleared on app restart.
final Map<String, List> _playlistRecommendationsCache = {};

/// Gets playlist-seeded recommendations, reusing cached results and returning an empty list on failure.
Future<List> getRecommendedSongsForPlaylist(
  String playlistId,
  List playlistSongs,
) async {
  try {
    final existingIds = playlistSongs
        .whereType<Map>()
        .map((song) => song['ytid']?.toString())
        .toSet();

    final cached = _playlistRecommendationsCache[playlistId];
    if (cached != null) {
      final stillFresh = cached
          .where((song) => !existingIds.contains(song['ytid']?.toString()))
          .toList();
      if (stillFresh.isNotEmpty) return stillFresh;
    }

    final seeds = _sampleSeedSongs(
      playlistSongs,
      _playlistRecommendationSeedCount,
    );
    final recommendations = await _getRecommendationsFromSeedSongs(seeds);
    final filtered = recommendations
        .where((song) => !existingIds.contains(song['ytid']?.toString()))
        .toList();

    _playlistRecommendationsCache[playlistId] = filtered;
    return filtered;
  } catch (e, stackTrace) {
    logger.log(
      'Error in getRecommendedSongsForPlaylist',
      error: e,
      stackTrace: stackTrace,
    );
    return [];
  }
}

/// Uniformly samples up to [count] valid songs in one pass without copying or shuffling the playlist.
List<Map> _sampleSeedSongs(List songs, int count) {
  final random = Random();
  final reservoir = <Map>[];
  var seen = 0;

  for (final song in songs) {
    if (song is! Map || (song['ytid']?.toString() ?? '').isEmpty) continue;
    seen++;
    if (reservoir.length < count) {
      reservoir.add(song);
    } else {
      final slot = random.nextInt(seen);
      if (slot < count) reservoir[slot] = song;
    }
  }

  return reservoir;
}

Future<List> _getRecommendationsFromMixedSources() async {
  final recommendationSources = <Iterable<dynamic>>[
    userLikedSongsList.value,
    userRecentlyPlayed.value,
  ];

  if (globalSongs.isEmpty) {
    const playlistId = 'PLgzTt0k8mXzEk586ze4BjvDXR7c-TUSnx';
    globalSongs = await getSongsFromPlaylist(playlistId);
  }
  recommendationSources.add(globalSongs.take(10));

  if (userCustomPlaylists.value.isNotEmpty) {
    for (final userPlaylist in userCustomPlaylists.value) {
      final playlistSongs = userPlaylist['list'] as List;
      recommendationSources.add(_sampleSeedSongs(playlistSongs, 5));
    }
  }

  return sampleUniqueSongs(recommendationSources, 15);
}

Future<void> updateSongLikeStatus(
  dynamic songId,
  bool add, {
  Map? songData,
}) async {
  try {
    final normalizedSongId = songId?.toString().trim() ?? '';
    if (normalizedSongId.isEmpty) return;

    final updateToken = ++_songLikeUpdateToken;
    _latestSongLikeUpdateTokens[normalizedSongId] = updateToken;

    final songToAdd = add
        ? await _resolveSongForLikedStatus(normalizedSongId, songData)
        : null;

    if (_latestSongLikeUpdateTokens[normalizedSongId] != updateToken) {
      return;
    }

    final updatedLikedSongs = _deduplicateLikedSongs(userLikedSongsList.value);

    if (add) {
      if (songToAdd != null &&
          !updatedLikedSongs.any(
            (song) => song['ytid']?.toString() == normalizedSongId,
          )) {
        updatedLikedSongs.insert(0, songToAdd);
      }
    } else {
      updatedLikedSongs.removeWhere(
        (song) => song['ytid']?.toString() == normalizedSongId,
      );
    }

    if (_likedSongIdsAreEqual(userLikedSongsList.value, updatedLikedSongs))
      return;

    userLikedSongsList.value = updatedLikedSongs;
    unawaited(
      addOrUpdateData<List>('user', 'likedSongs', userLikedSongsList.value),
    );
  } catch (e, stackTrace) {
    logger.log(
      'Error updating song like status',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

Future<Map?> _resolveSongForLikedStatus(String songId, Map? songData) async {
  if (songData?['ytid']?.toString() == songId) {
    return Map<String, dynamic>.from(songData!);
  }

  final cachedSong = findSongByYtid(userLikedSongsList.value, songId);
  if (cachedSong != null) return Map<String, dynamic>.from(cachedSong);

  return getSongDetails(userLikedSongsList.value.length, songId);
}

List _deduplicateLikedSongs(Iterable<dynamic> likedSongs) {
  final seenSongIds = <String>{};
  final deduplicatedSongs = [];

  for (final song in likedSongs) {
    if (song is! Map) {
      deduplicatedSongs.add(song);
      continue;
    }

    final songId = song['ytid']?.toString();
    if (songId == null || songId.isEmpty) {
      deduplicatedSongs.add(song);
      continue;
    }

    if (seenSongIds.add(songId)) {
      deduplicatedSongs.add(song);
    }
  }

  return deduplicatedSongs;
}

bool _likedSongIdsAreEqual(List previous, List updated) {
  if (previous.length != updated.length) return false;

  for (var i = 0; i < previous.length; i++) {
    final previousSong = previous[i];
    final updatedSong = updated[i];
    if (previousSong is! Map || updatedSong is! Map) {
      if (previousSong != updatedSong) return false;
      continue;
    }

    if (previousSong['ytid']?.toString() != updatedSong['ytid']?.toString()) {
      return false;
    }
  }

  return true;
}

Future<void> renameSongInLikedSongs(
  dynamic songId,
  String newTitle,
  String newArtist,
) async {
  try {
    final songIndex = userLikedSongsList.value.indexWhere(
      (song) => song['ytid'] == songId,
    );

    if (songIndex != -1) {
      final updatedList = List.from(userLikedSongsList.value);
      updatedList[songIndex] = Map.from(updatedList[songIndex] as Map)
        ..['title'] = newTitle
        ..['artist'] = newArtist;
      userLikedSongsList.value = updatedList;

      unawaited(
        addOrUpdateData<List>('user', 'likedSongs', userLikedSongsList.value),
      );
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error renaming song in liked songs',
      error: e,
      stackTrace: stackTrace,
    );
    rethrow;
  }
}

bool isSongAlreadyLiked(songIdToCheck) {
  final songId = songIdToCheck?.toString();
  return songId != null && _cachedLikedSongIds.contains(songId);
}

bool isPlaylistAlreadyLiked(playlistIdToCheck) {
  final playlistId = playlistIdToCheck?.toString();
  if (playlistId == null || playlistId.isEmpty) return false;
  return userLikedPlaylists.value.any(
    (playlist) => playlist['ytid']?.toString() == playlistId,
  );
}

bool isRadioStationLiked(String radioStationId) {
  return userLikedRadioStations.value.contains(radioStationId);
}

Future<void> addRadioStationToLiked(String radioStationId) async {
  if (!userLikedRadioStations.value.contains(radioStationId)) {
    final updatedList = List<String>.from(userLikedRadioStations.value)
      ..add(radioStationId);
    userLikedRadioStations.value = updatedList;
    await addOrUpdateData<List<String>>(
      'user',
      'likedRadioStations',
      updatedList,
    );
  }
}

Future<void> removeRadioStationFromLiked(String radioStationId) async {
  if (userLikedRadioStations.value.contains(radioStationId)) {
    final updatedList = List<String>.from(userLikedRadioStations.value)
      ..remove(radioStationId);
    userLikedRadioStations.value = updatedList;
    unawaited(
      addOrUpdateData<List<String>>('user', 'likedRadioStations', updatedList),
    );
  }
}

bool isSongAlreadyOffline(songIdToCheck) {
  final songId = songIdToCheck?.toString();
  return songId != null && _cachedOfflineSongIds.contains(songId);
}

bool isPlaylistFullyOffline(List songs) {
  if (songs.isEmpty) return false;
  final offlineIds = userOfflineSongs.value.map((s) => s['ytid']).toSet();
  return songs.every((s) => offlineIds.contains(s['ytid']));
}

Map<String, dynamic> getOfflineSongByYtid(String ytid) {
  try {
    final song = userOfflineSongs.value.firstWhere(
      (s) => s['ytid'] == ytid,
      orElse: () => <String, dynamic>{},
    );
    return Map<String, dynamic>.from(song);
  } catch (_) {
    return <String, dynamic>{};
  }
}

Future<List<String>> getSearchSuggestions(String query) async {
  // Custom implementation:

  // const baseUrl = 'https://suggestqueries.google.com/complete/search';
  // final parameters = {
  //   'client': 'firefox',
  //   'ds': 'yt',
  //   'q': query,
  // };

  // final uri = Uri.parse(baseUrl).replace(queryParameters: parameters);

  // try {
  //   final response = await http.get(
  //     uri,
  //     headers: {
  //       'User-Agent':
  //           'Mozilla/5.0 (Windows NT 10.0; rv:96.0) Gecko/20100101 Firefox/96.0',
  //     },
  //   );

  //   if (response.statusCode == 200) {
  //     final suggestions = jsonDecode(response.body)[1] as List<dynamic>;
  //     final suggestionStrings = suggestions.cast<String>().toList();
  //     return suggestionStrings;
  //   }
  // } catch (e, stackTrace) {
  //   logger.log('Error in getSearchSuggestions:$e\n$stackTrace');
  // }

  // Built-in implementation:

  final suggestions = await ytClient.search.getQuerySuggestions(query);

  return suggestions;
}

// Throws on network, HTTP and parsing failure instead of swallowing it, so
// callers that need to tell "confirmed no segments" apart from "failed to
// fetch" (e.g. the offline cache, which must not persist a false negative)
// can do so.
Future<List<Map<String, int>>> _fetchSkipSegments(String id) async {
  final res = await ProxyManager().getProxiedResponse(
    Uri(
      scheme: 'https',
      host: 'sponsor.ajay.app',
      path: '/api/skipSegments',
      queryParameters: {
        'videoID': id,
        'category': [
          'sponsor',
          'selfpromo',
          'interaction',
          'intro',
          'outro',
          'music_offtopic',
        ],
        'actionType': 'skip',
      },
    ),
  );
  // 404 is how the API answers "this video has no segments", so it is a real
  // empty result and safe to remember. Any other non-200 is a failure, and
  // throwing keeps it from being stored as a confirmed "no segments".
  if (res.statusCode == 404 || res.body == 'Not Found') return [];
  if (res.statusCode != 200) {
    throw HttpException('SponsorBlock responded ${res.statusCode} for $id');
  }

  final data = jsonDecode(res.body);
  final segments = data.map((obj) {
    return Map.castFrom<String, dynamic, String, int>({
      'start': obj['segment'].first.toInt(),
      'end': obj['segment'].last.toInt(),
    });
  }).toList();
  return List.castFrom<dynamic, Map<String, int>>(segments);
}

Future<List<Map<String, int>>> getSkipSegments(String id) async {
  try {
    return await _fetchSkipSegments(id);
  } catch (e, stackTrace) {
    logger.log('Error in getSkipSegments', error: e, stackTrace: stackTrace);
    return [];
  }
}

/// The first song related to [songYtId] whose ytid is not in [excludedYtIds].
Future<Map<String, dynamic>?> getSimilarSong(
  String songYtId, {
  Set<String> excludedYtIds = const {},
}) async {
  try {
    final song = await ytClient.videos.get(songYtId);
    final relatedSongs = await ytClient.videos.getRelatedVideos(song) ?? [];

    for (final video in relatedSongs) {
      final candidate = returnSongLayout(0, video);
      if (!excludedYtIds.contains(candidate['ytid']?.toString())) {
        return candidate;
      }
    }
    logger.log('No new related songs found for $songYtId');
  } catch (e, stackTrace) {
    logger.log(
      'Error while fetching next similar song:',
      error: e,
      stackTrace: stackTrace,
    );
  }
  return null;
}

/// In-memory cache of the audio stream picked for a song at the current
/// quality setting. The Hive cache only keeps the URL, so without this every
/// caller that needs the stream itself (bitrate, codec) would fetch the
/// manifest again right after playback already resolved it.
final Map<String, ({AudioOnlyStreamInfo stream, DateTime resolvedAt})>
_selectedAudioStreams = {};

/// The Zen fast-path result behind a song, when that is where its stream came
/// from. Playback uses it to choose the wider throttled chunk size.
final Map<String, ZenStream> _zenStreams = {};

/// Metadata for the stream URL most recently resolved or loaded from cache for
/// a song at the current quality. A Hive cache hit has no manifest in memory,
/// so this is what lets the loopback proxy skip its length probe on a warm
/// start.
final Map<String, ({CachedStreamMetadata metadata, DateTime cachedAt})>
_cachedStreamMetadata = {};

const _maxSelectedAudioStreams = 50;

String _selectedAudioStreamKey(String songId) =>
    '${songId}_${audioQualitySetting.value}';

void _rememberCachedStreamMetadata(
  String songId,
  CachedStreamMetadata metadata, {
  required DateTime cachedAt,
}) {
  final key = _selectedAudioStreamKey(songId);
  if (_cachedStreamMetadata.length >= _maxSelectedAudioStreams &&
      !_cachedStreamMetadata.containsKey(key)) {
    _cachedStreamMetadata.remove(_cachedStreamMetadata.keys.first);
  }
  _cachedStreamMetadata[key] = (metadata: metadata, cachedAt: cachedAt);
}

CachedStreamMetadata? _knownCachedStreamMetadata(String songId) {
  final key = _selectedAudioStreamKey(songId);
  final entry = _cachedStreamMetadata[key];
  if (entry == null) return null;

  if (!StreamUrlCachePolicy.isUsable(
    url: entry.metadata.url,
    cachedAt: entry.cachedAt,
    now: DateTime.now(),
    poTokenBound: entry.metadata.poTokenBound,
    signedIn: entry.metadata.signedIn,
  )) {
    _cachedStreamMetadata.remove(key);
    return null;
  }
  return entry.metadata;
}

/// Returns the stream resolved earlier for a song, unless its URL is no longer
/// usable.
AudioOnlyStreamInfo? _getSelectedAudioStream(String songId) {
  final key = _selectedAudioStreamKey(songId);
  final entry = _selectedAudioStreams[key];
  if (entry == null) return null;

  if (!StreamUrlCachePolicy.isUsable(
    url: entry.stream.url.toString(),
    cachedAt: entry.resolvedAt,
    now: DateTime.now(),
  )) {
    _selectedAudioStreams.remove(key);
    return null;
  }

  return entry.stream;
}

void _cacheSelectedAudioStream(String songId, AudioOnlyStreamInfo stream) {
  final key = _selectedAudioStreamKey(songId);
  if (_selectedAudioStreams.length >= _maxSelectedAudioStreams &&
      !_selectedAudioStreams.containsKey(key)) {
    _selectedAudioStreams.remove(_selectedAudioStreams.keys.first);
  }

  _selectedAudioStreams[key] = (stream: stream, resolvedAt: DateTime.now());
}

/// MIME type of an InnerTube audio stream's container.
String? _contentTypeForStream(AudioOnlyStreamInfo stream) {
  switch (stream.container.name) {
    case 'mp4':
      return 'audio/mp4';
    case 'webm':
      return 'audio/webm';
    case '3gpp':
      return 'audio/3gpp';
    default:
      return null;
  }
}

/// Whether [songId]'s current stream was minted by the Zen fast path and is
/// throttled.
///
/// Only a still-cached Zen result counts: once the selected stream expires or
/// the fallback ladder takes over, playback keeps the normal 1 MB range.
bool knownZenStreamThrottledFor(String songId) {
  final zen = _zenStreams[songId];
  if (zen == null || !zen.stream.isThrottled) return false;
  final selected = _getSelectedAudioStream(songId);
  return selected != null && selected.url == zen.stream.url;
}

/// Drops every cached form of a song's stream, so the next request resolves
/// it again. Used when a cached URL turns out to be dead.
Future<void> invalidateSongStreamCache(String songId) async {
  final key = _selectedAudioStreamKey(songId);
  _selectedAudioStreams.remove(key);
  _cachedStreamMetadata.remove(key);
  _zenStreams.remove(songId);
  ZenStreamResolver.instance.invalidate(songId);
  clearUnplayableVerdict(songId);
  final cacheKey = 'song_${songId}_${audioQualitySetting.value}_url';
  await deleteData('cache', cacheKey);
  await deleteData('cache', '${cacheKey}_date');
}

/// Manifest resolves in flight, keyed by song id. A background preload and a
/// playback request for the same track used to race two full client ladders;
/// sharing the future means the second one waits on the first instead.
final Map<String, Future<AudioOnlyStreamInfo?>> _inFlightAudioStreams = {};

/// Fetches the best available audio stream for a song.
Future<AudioOnlyStreamInfo?> fetchBestAudioStream(String? songId) {
  if (songId == null || songId.isEmpty) {
    logger.log('fetchBestAudioStream: songId is null or empty');
    return Future.value();
  }

  final cachedStream = _getSelectedAudioStream(songId);
  if (cachedStream != null) return Future.value(cachedStream);

  final inFlight = _inFlightAudioStreams[songId];
  if (inFlight != null) return inFlight;

  final future = _fetchBestAudioStream(songId);
  _inFlightAudioStreams[songId] = future;
  unawaited(
    future.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_inFlightAudioStreams[songId], future)) {
        _inFlightAudioStreams.remove(songId);
      }
    }),
  );
  return future;
}

Future<AudioOnlyStreamInfo?> _fetchBestAudioStream(String songId) async {
  try {
    // Zen fast path: three tokenless identities, no watch page and no
    // boundary probe. The full ladder below still runs when they all refuse
    // the track, so nothing is lost.
    if (!useProxy.value) {
      final zen = await ZenStreamResolver.instance.resolve(
        songId,
        youtube: ytClient,
      );
      if (zen != null) {
        _zenStreams[songId] = zen;
        _cacheSelectedAudioStream(songId, zen.stream);
        return zen.stream;
      }
    }

    final manifest = await _fetchStreamManifest(songId);
    final audioStream = manifest?.audioOnly;
    if (audioStream == null || audioStream.isEmpty) {
      logger.log('fetchBestAudioStream: no audio streams for $songId');
      return null;
    }

    final selectedStream = selectAudioOnlyStreamForQuality(audioStream);
    if (selectedStream == null) {
      logger.log(
        'fetchBestAudioStream: no compatible audio streams for $songId',
      );
      return null;
    }

    _cacheSelectedAudioStream(songId, selectedStream);
    return selectedStream;
  } on TimeoutException catch (_) {
    logger.log('fetchBestAudioStream request timed out for $songId');
    return null;
  } catch (e, stackTrace) {
    logger.log(
      'Error while fetching best audio stream',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}

/// Byte length of the audio file resolved for [songId] this session, when the
/// manifest is still in memory or the cached URL remembered its size. Used by
/// the loopback stream proxy so the player can seek without an extra length
/// probe.
int? knownStreamLengthFor(String songId) {
  return _getSelectedAudioStream(songId)?.size.totalBytes ??
      _knownCachedStreamMetadata(songId)?.totalBytes;
}

/// MIME type of the container resolved for [songId] this session.
String? knownStreamCodecFor(String songId) =>
    _getSelectedAudioStream(songId)?.codec.toString();

String? knownStreamContentTypeFor(String songId) {
  final selected = _getSelectedAudioStream(songId);
  if (selected != null) {
    final fromStream = _contentTypeForStream(selected);
    if (fromStream != null) return fromStream;
  }
  return _knownCachedStreamMetadata(songId)?.contentType;
}

/// Registers the streaming sources that sit beside YouTube.
///
/// YouTube Music is the primary source and stays in the InnerTube ladder; the
/// registry only holds what can be asked after it refuses a track.
bool _sourcesRegistered = false;

void _ensureSources() {
  if (_sourcesRegistered) return;
  _sourcesRegistered = true;
  SourceRegistry.register(JioSaavnSource());
  SourceRegistry.register(SpotifySource());
}

/// URL resolves in flight, keyed by song id, quality and resolver flags.
final Map<String, Future<String?>> _inFlightSongUrls = {};

/// Resolves a playable stream URL for a song (cached when possible).
///
/// [skipSignedIn] forces the anonymous resolver. Playback retries use it after
/// a signed-in URL failed so the retry cannot return the same broken stream.
///
/// [title] and [artist] let a fallback source recognise the track when every
/// YouTube identity has refused it. They are only used after that point.
Future<String?> fetchSongStreamUrl(
  String songId,
  bool isLive, {
  bool skipSignedIn = false,
  String? title,
  String? artist,
  Duration? duration,
}) {
  if (songId.isEmpty) {
    logger.log('fetchSongStreamUrl: songId is empty');
    return Future.value();
  }

  final key = '$songId|${audioQualitySetting.value}|$skipSignedIn|$isLive';
  final inFlight = _inFlightSongUrls[key];
  if (inFlight != null) return inFlight;

  final future = _fetchSongStreamUrl(
    songId,
    isLive,
    skipSignedIn: skipSignedIn,
    title: title,
    artist: artist,
    duration: duration,
  );
  _inFlightSongUrls[key] = future;
  final watch = Stopwatch()..start();
  unawaited(
    future.then<void>(
      (url) => logger.log(
        'stream timing: url ${url == null ? 'miss' : 'ok'} for $songId '
        'took ${watch.elapsedMilliseconds}ms',
      ),
      onError: (Object error, StackTrace stackTrace) => logger.log(
        'stream timing: url failed for $songId after '
        '${watch.elapsedMilliseconds}ms',
        error: error,
        stackTrace: stackTrace,
      ),
    ),
  );
  unawaited(
    future.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_inFlightSongUrls[key], future)) {
        _inFlightSongUrls.remove(key);
      }
    }),
  );
  return future;
}

/// A resolved stream URL plus the metadata that is cached with it.
class _ResolvedStreamUrl {
  const _ResolvedStreamUrl({required this.url, required this.metadata});

  final String url;
  final CachedStreamMetadata metadata;
}

/// Stores [metadata] in memory and in the Hive URL cache.
///
/// The write is awaited so the entry and its `${cacheKey}_date` are in Hive
/// together before an upcoming preload or playback can read them back.
Future<void> _cacheResolvedStream(
  String songId,
  String cacheKey,
  CachedStreamMetadata metadata,
) async {
  final now = DateTime.now();
  _rememberCachedStreamMetadata(songId, metadata, cachedAt: now);
  if (metadata.signedIn) {
    // The anonymous resolve may still be in flight; make sure its cached
    // manifest is not mistaken for the signed-in URL when choosing chunking
    // and stream metadata.
    final key = _selectedAudioStreamKey(songId);
    _selectedAudioStreams.remove(key);
    _zenStreams.remove(songId);
  }
  try {
    await addOrUpdateData<Map<String, dynamic>>(
      'cache',
      cacheKey,
      metadata.toJson(),
    );
  } catch (e, stackTrace) {
    logger.log(
      'Failed to cache stream URL for $songId',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

/// D2: opportunistic signed-in resolution. Returns null unless the user opted
/// in *and* YouTube handed back a plain audio URL, so the anonymous path stays
/// the default.
Future<_ResolvedStreamUrl?> _tryResolveSignedInStream(String songId) async {
  final signedInUrl = await ytMusicPlaybackService.tryResolveStreamUrl(songId);
  if (signedInUrl == null || signedInUrl.isEmpty) return null;

  return _ResolvedStreamUrl(
    url: signedInUrl,
    metadata: CachedStreamMetadata(
      url: signedInUrl,
      source: 'signed-in',
      signedIn: true,
      poTokenBound: StreamUrlCachePolicy.isPoTokenBound(signedInUrl),
    ),
  );
}

/// Resolves the anonymous stream, reusing one already resolved for this song.
Future<_ResolvedStreamUrl?> _resolveAnonymousStreamUrl(String songId) async {
  final selectedStream = await fetchBestAudioStream(songId);
  if (selectedStream == null) return null;

  final url = selectedStream.url.toString();
  final zenUrl = _zenStreams[songId]?.stream.url.toString();

  return _ResolvedStreamUrl(
    url: url,
    metadata: CachedStreamMetadata(
      url: url,
      totalBytes: selectedStream.size.totalBytes,
      contentType: _contentTypeForStream(selectedStream),
      source: zenUrl == url ? 'zen' : 'innertube',
      poTokenBound: StreamUrlCachePolicy.isPoTokenBound(url),
    ),
  );
}

Future<String?> _fetchSongStreamUrl(
  String songId,
  bool isLive, {
  bool skipSignedIn = false,
  String? title,
  String? artist,
  Duration? duration,
}) async {
  try {
    if (isLive) {
      final streamInfo = await ytClient.videos.streamsClient
          .getHttpLiveStreamUrl(VideoId(songId));
      return streamInfo;
    }

    final cacheKey = 'song_${songId}_${audioQualitySetting.value}_url';

    // Fast path first. Account sync and background preloads both resolve
    // through here, so a cached URL must never wait on the network.
    final cached = await _getCachedStreamMetadata(songId, cacheKey);
    if (cached != null) {
      return cached.url;
    }

    // Race the optional signed-in resolver against the anonymous one. Signed-in
    // only wins if it answers inside the hedge window (or before the anonymous
    // path finishes); a slow experiment no longer delays playback.
    final race = await runHedged<_ResolvedStreamUrl>(
      taskCount: skipSignedIn ? 1 : 2,
      hedgeDelay: _signedInHedgeDelay,
      budget: _streamResolveBudget,
      attempt: (index) async {
        if (!skipSignedIn && index == 0) {
          return _tryResolveSignedInStream(songId);
        }
        return _resolveAnonymousStreamUrl(songId);
      },
    );

    if (race.succeeded) {
      final resolved = race.value!;
      await _cacheResolvedStream(songId, cacheKey, resolved.metadata);
      logger.log(
        'stream timing: url ready for $songId from '
        '${resolved.metadata.source}',
      );
      return resolved.url;
    }

    // YouTube refused every identity. Ask an add-on source (when it has the
    // metadata to recognise the track) and the Cobalt bridge at the same time:
    // only the public video id and track metadata leave the device, and the
    // first URL that comes back wins.
    final canBridge =
        crossSourceFallbackEnabled.value &&
        title != null &&
        artist != null &&
        title.trim().isNotEmpty &&
        artist.trim().isNotEmpty;
    final canCobalt = !isSongMarkedUnplayable(songId);

    Future<_ResolvedStreamUrl?> bridgeAttempt() async {
      if (!canBridge) return null;
      _ensureSources();
      final bridged = await SourceRegistry.resolveFallback(
        title: title,
        artist: artist,
        duration: duration,
      );
      if (bridged == null || bridged.isEmpty) return null;
      return _ResolvedStreamUrl(
        url: bridged,
        metadata: CachedStreamMetadata(
          url: bridged,
          source: 'source',
          poTokenBound: StreamUrlCachePolicy.isPoTokenBound(bridged),
        ),
      );
    }

    Future<_ResolvedStreamUrl?> cobaltAttempt() async {
      if (!canCobalt) return null;
      final remoteUrl = await resolveRemoteAudioUrl(songId);
      if (remoteUrl == null || remoteUrl.isEmpty) return null;
      return _ResolvedStreamUrl(
        url: remoteUrl,
        metadata: CachedStreamMetadata(
          url: remoteUrl,
          source: 'cobalt',
          poTokenBound: StreamUrlCachePolicy.isPoTokenBound(remoteUrl),
        ),
      );
    }

    final fallback = await runHedged<_ResolvedStreamUrl>(
      taskCount: 2,
      hedgeDelay: Duration.zero,
      budget: _fallbackRaceBudget,
      attempt: (index) => index == 0 ? bridgeAttempt() : cobaltAttempt(),
    );
    if (fallback.succeeded) {
      final resolved = fallback.value!;
      await _cacheResolvedStream(songId, cacheKey, resolved.metadata);
      logger.log(
        'stream timing: url ready for $songId from '
        '${resolved.metadata.source}',
      );
      return resolved.url;
    }

    logger.log('fetchSongStreamUrl: no audio streams for $songId');
    return null;
  } on TimeoutException catch (_) {
    logger.log('fetchSongStreamUrl request timed out for $songId');
    return null;
  } catch (e, stackTrace) {
    logger.log(
      'Error in fetchSongStreamUrl for $songId:',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}

Future<Map<String, dynamic>> getSongDetails(
  int songIndex,
  String songId,
) async {
  try {
    final song = await ytClient.videos.get(songId);
    return returnSongLayout(songIndex, song);
  } catch (e, stackTrace) {
    logger.log(
      'Error while getting song details',
      error: e,
      stackTrace: stackTrace,
    );
    rethrow;
  }
}

Lyrics? _lastLyricsResult;
int _lyricsRequestCounter = 0;

/// Plain-text version of [result] as shown for unsynced lyrics.
String formatPlainLyrics(Lyrics result) {
  final cleanText = result.text
      .replaceAll(RegExp('<[^>]+>'), '')
      .replaceAll(RegExp(r'\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]'), '')
      .trim();
  final attribution = result.credit ?? '© ${result.source}';
  return '$cleanText\n\n$attribution'
      .replaceAll(RegExp(r'\n{4,}'), '\n\n')
      .replaceAll(RegExp(r'\n{3}'), '\n\n');
}

/// Fetches lyrics for a song, keeping timestamps when the provider has them.
///
/// [videoId] is the YouTube id of the upload; providers keyed on the exact
/// video (Unison) use it for a precise lookup instead of a title search.
Future<Lyrics?> getSongLyricsResult(
  String? artist,
  String title, {
  Duration? duration,
  String? album,
  String? videoId,
  String? rawTitle,
  String? rawArtist,
}) async {
  if (artist == null) return null;
  final key = '$artist - $title - ${videoId ?? ''} - ${rawTitle ?? ''}';
  final configuredKey = '$key - ${lyricsProviderConfigSignature()}';
  if (lastFetchedLyrics == configuredKey) return _lastLyricsResult;

  lyrics.value = null;
  final requestId = ++_lyricsRequestCounter;
  final result = await LyricsManager().fetchLyricsResult(
    TrackInfo(
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      videoId: videoId,
      rawTitle: rawTitle,
      rawArtist: rawArtist,
    ),
  );
  if (result == null) return null;

  // Ignore the response if the user already moved on to another song.
  if (requestId == _lyricsRequestCounter) {
    _lastLyricsResult = result;
    lyrics.value = formatPlainLyrics(result);
    lastFetchedLyrics = configuredKey;
  }
  return result;
}

Future<String?> getSongLyrics(
  String? artist,
  String title, {
  Duration? duration,
  String? album,
  String? videoId,
  String? rawTitle,
  String? rawArtist,
}) async {
  final result = await getSongLyricsResult(
    artist,
    title,
    duration: duration,
    album: album,
    videoId: videoId,
    rawTitle: rawTitle,
    rawArtist: rawArtist,
  );
  return result == null ? null : formatPlainLyrics(result);
}

Future<bool> makeSongOffline(dynamic song) async {
  try {
    final String? ytid = song['ytid'];

    if (ytid == null || ytid.isEmpty) {
      logger.log('makeSongOffline: song["ytid"] is null or empty');
      return false;
    }

    if (isSongAlreadyOffline(ytid)) {
      final existingPath = FilePaths.getAudioPath(ytid);
      if (await File(existingPath).exists()) {
        unawaited(cacheSponsorBlockSegments(ytid));
        return true;
      }
    }

    final offlineSong = Map<String, dynamic>.from(song as Map);

    final audioPath = FilePaths.getAudioPath(ytid);
    final audioFile = File(audioPath);
    final artworkPath = FilePaths.getArtworkPath(ytid);

    await audioFile.parent.create(recursive: true);

    int? audioBitrateKbps;
    String? audioCodec;
    IOSink? fileStream;
    try {
      final audioManifest = await fetchBestAudioStream(ytid);
      if (audioManifest == null) {
        logger.log('makeSongOffline: audioManifest is null for $ytid');
        return false;
      }
      audioBitrateKbps = audioManifest.bitrate.kiloBitsPerSecond.round();
      audioCodec = audioManifest.audioCodec;

      final stream = ytClient.videos.streamsClient.get(audioManifest);
      fileStream = audioFile.openWrite();
      await stream.pipe(fileStream);
      await fileStream.flush();
      await fileStream.close();
      fileStream = null;
    } catch (e, stackTrace) {
      logger.log(
        'Error downloading audio file',
        error: e,
        stackTrace: stackTrace,
      );
      try {
        await fileStream?.close();
      } catch (_) {}
      if (await audioFile.exists()) {
        await audioFile.delete();
      }
      return false;
    }

    try {
      if (offlineSong['highResImage'] != null &&
          offlineSong['highResImage'].toString().isNotEmpty) {
        final _artworkFile = await _downloadAndSaveArtworkFile(
          offlineSong['highResImage'],
          artworkPath,
        );

        if (_artworkFile != null && await _artworkFile.exists()) {
          offlineSong['artworkPath'] = artworkPath;
        } else {
          logger.log(
            'Artwork download failed or file does not exist for $ytid',
          );
          offlineSong['artworkPath'] = null;
        }
      }
    } catch (e, stackTrace) {
      logger.log('Error downloading artwork', error: e, stackTrace: stackTrace);
      offlineSong['artworkPath'] = null;
    }

    offlineSong['audioPath'] = audioFile.path;
    offlineSong['audioBitrateKbps'] = audioBitrateKbps;
    offlineSong['audioCodec'] = audioCodec;
    offlineSong['dateAdded'] = DateTime.now().millisecondsSinceEpoch;

    try {
      final existingIndex = userOfflineSongs.value.indexWhere(
        (s) => s['ytid'] == ytid,
      );

      final updatedOfflineSongs = List.from(userOfflineSongs.value);
      if (existingIndex != -1) {
        updatedOfflineSongs[existingIndex] = offlineSong;
      } else {
        updatedOfflineSongs.add(offlineSong);
      }
      userOfflineSongs.value = updatedOfflineSongs;

      unawaited(
        addOrUpdateData<List>(
          'userNoBackup',
          'offlineSongs',
          userOfflineSongs.value,
        ),
      );

      unawaited(cacheSponsorBlockSegments(ytid));
    } catch (e, st) {
      logger.log(
        'Error updating global offline songs list',
        error: e,
        stackTrace: st,
      );
    }

    return true;
  } catch (e, stackTrace) {
    logger.log('Error making song offline', error: e, stackTrace: stackTrace);
    return false;
  }
}

Future<void> _deleteFileIfExists(File file, String errorDescription) async {
  try {
    if (await file.exists()) {
      await file.delete(recursive: true);
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error deleting $errorDescription',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

Future<bool> removeSongFromOffline(dynamic songId) async {
  try {
    final audioPath = FilePaths.getAudioPath(songId);
    final artworkPath = FilePaths.getArtworkPath(songId);

    await Future.wait([
      _deleteFileIfExists(File(audioPath), 'audio file'),
      _deleteFileIfExists(File(artworkPath), 'artwork file'),
    ]);

    try {
      userOfflineSongs.value = List.from(userOfflineSongs.value)
        ..removeWhere((song) => song['ytid'] == songId);
      unawaited(
        addOrUpdateData<List>(
          'userNoBackup',
          'offlineSongs',
          userOfflineSongs.value,
        ),
      );
    } catch (e, st) {
      logger.log(
        'Error updating offline songs registry after removal',
        error: e,
        stackTrace: st,
      );
    }

    return true;
  } catch (e, stackTrace) {
    logger.log(
      'Error removing song from offline storage',
      error: e,
      stackTrace: stackTrace,
    );
    return false;
  }
}

const _sponsorCallSpacing = Duration(seconds: 1);
Future<void> _sponsorSerialChain = Future.value();

/// Runs SponsorBlock lookups one at a time, spaced out, so that a playlist
/// download finishing several songs at once does not fire them all together.
Future<T> _sponsorSerialCall<T>(Future<T> Function() action) {
  final result = _sponsorSerialChain.then((_) => action());
  _sponsorSerialChain = result
      .then((_) {}, onError: (_) {})
      .then((_) => Future<void>.delayed(_sponsorCallSpacing));
  return result;
}

/// Stores the SponsorBlock segments of a downloaded song next to the download
/// itself, so they last exactly as long as it does: they are not backed up,
/// they never expire, and removing the song removes them.
///
/// Looked up once per song: a stored result — including a confirmed empty one —
/// is never fetched again.
Future<void> cacheSponsorBlockSegments(String ytid) async {
  try {
    if (getOfflineSongByYtid(ytid)['sponsorSegments'] != null) return;

    // Two attempts, spaced out by the queue above; a failure stores nothing so
    // it is not mistaken for a confirmed "no segments", and is looked up again
    // the next time the song plays.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final segments = await _sponsorSerialCall(
          () => _fetchSkipSegments(ytid),
        );
        await _storeSponsorBlockSegments(ytid, segments);
        return;
      } catch (_) {
        continue;
      }
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error caching sponsor block for $ytid',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

Future<void> _storeSponsorBlockSegments(
  String ytid,
  List<Map<String, int>> segments,
) async {
  final index = userOfflineSongs.value.indexWhere((s) => s['ytid'] == ytid);
  // The song was removed while the lookup was in flight.
  if (index == -1) return;

  final updatedOfflineSongs = List.from(userOfflineSongs.value);
  updatedOfflineSongs[index] = {
    ...Map<String, dynamic>.from(updatedOfflineSongs[index] as Map),
    'sponsorSegments': segments,
  };
  userOfflineSongs.value = updatedOfflineSongs;
  await addOrUpdateData<List>(
    'userNoBackup',
    'offlineSongs',
    userOfflineSongs.value,
  );
}

/// The stored segments of a downloaded song, or null when it has none stored
/// yet. An empty list means the song was looked up and has no segments.
List<Map<String, int>>? getCachedSponsorBlockSegments(String ytid) {
  final stored = getOfflineSongByYtid(ytid)['sponsorSegments'];
  if (stored is! List) return null;
  return [for (final segment in stored) Map<String, int>.from(segment as Map)];
}

Future<File?> _downloadAndSaveArtworkFile(String url, String filePath) async {
  try {
    final response = await ProxyManager().getProxiedResponse(Uri.parse(url));

    if (response.statusCode == 200) {
      final file = File(filePath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(response.bodyBytes);

      // Validate that the file was actually written
      if (await file.exists() && await file.length() > 0) {
        return file;
      } else {
        logger.log('Artwork file was not written properly: $filePath');
        return null;
      }
    } else {
      logger.log(
        'Failed to download file. Status code: ${response.statusCode}',
      );
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error downloading and saving file',
      error: e,
      stackTrace: stackTrace,
    );
  }

  return null;
}

const recentlyPlayedSongsLimit = 100;

/// Updates the recently played list and listening count for [songId].
///
/// When [songFallback] is provided, its metadata is used to seed the history
/// entry if the song has never been played before. This avoids a network
/// request when registering offline songs whose metadata is already available
/// locally (e.g. from [userOfflineSongs]).
Future<void> updateRecentlyPlayed(dynamic songId, {Map? songFallback}) async {
  try {
    final now = DateTime.now();

    if (userRecentlyPlayed.value.isNotEmpty &&
        userRecentlyPlayed.value[0]['ytid'] == songId) {
      final updatedList = List.from(userRecentlyPlayed.value);
      final existing = Map.from(updatedList[0] as Map);
      existing['listeningCount'] = (existing['listeningCount'] ?? 0) + 1;
      existing['lastPlayed'] = now;
      updatedList[0] = existing;
      userRecentlyPlayed.value = updatedList;
      unawaited(
        addOrUpdateData<List>(
          'user',
          'recentlyPlayedSongs',
          userRecentlyPlayed.value,
        ),
      );
      return;
    }

    final existingIndex = userRecentlyPlayed.value.indexWhere(
      (song) => song['ytid'] == songId,
    );

    final updatedList = List.from(userRecentlyPlayed.value);

    if (existingIndex == -1 && updatedList.length >= recentlyPlayedSongsLimit) {
      updatedList.removeLast();
    }

    if (existingIndex != -1) {
      final song = Map.from(updatedList.removeAt(existingIndex) as Map);
      song['listeningCount'] = (song['listeningCount'] ?? 0) + 1;
      song['lastPlayed'] = now;
      updatedList.insert(0, song);
    } else {
      final dynamic fetchedSongDetails = songFallback != null
          ? Map<String, dynamic>.from(songFallback)
          : await getSongDetails(0, songId);

      if (fetchedSongDetails is! Map) {
        logger.log('Failed to update recently played: invalid song details');
        return;
      }

      final newSongDetails = Map<String, dynamic>.from(fetchedSongDetails);
      newSongDetails['ytid'] ??= songId;
      newSongDetails['listeningCount'] = 1;
      newSongDetails['lastPlayed'] = now;
      updatedList.insert(0, newSongDetails);
    }

    userRecentlyPlayed.value = updatedList;
    unawaited(
      addOrUpdateData<List>(
        'user',
        'recentlyPlayedSongs',
        userRecentlyPlayed.value,
      ),
    );
  } catch (e, stackTrace) {
    logger.log(
      'Error updating recently played',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

Future<void> removeFromRecentlyPlayed(dynamic songId) async {
  if (userRecentlyPlayed.value.any((song) => song['ytid'] == songId)) {
    userRecentlyPlayed.value = List.from(userRecentlyPlayed.value)
      ..removeWhere((song) => song['ytid'] == songId);
    unawaited(
      addOrUpdateData<List>(
        'user',
        'recentlyPlayedSongs',
        userRecentlyPlayed.value,
      ),
    );
  }
}
