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
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Version of the cross-device sync snapshot written by this app.
const int kSyncSnapshotVersion = 2;

/// Library lists stored as flat strings in the Hive `user` box.
const List<String> kSyncStringListKeys = <String>[
  'playlists',
  'pinnedPlaylistIds',
  'likedRadioStations',
];

/// Library lists stored as objects keyed by a stable id field.
const Map<String, String> kSyncMapListKeys = <String, String>{
  'customPlaylists': 'ytid',
  'likedPlaylists': 'ytid',
  'likedSongs': 'ytid',
  'recentlyPlayedSongs': 'ytid',
  'playlistFolders': 'id',
};

/// Portable user preferences that are safe to move between devices.
///
/// Account tokens, proxy configuration, offline mode, platform-specific icon
/// choices and local onboarding state are intentionally excluded.
const Set<String> kPortableSettingKeys = <String>{
  'themeIndex',
  'languageCode',
  'accentColor',
  'useSystemColor',
  'usePureBlackColor',
  'audioQuality',
  'showAudioQualityBadge',
  'syncedLyricsEnabled',
  'lyricsFontSize',
  'lyricsOffsetMs',
  'appleMusicLyricsEnabled',
  'liquidGlassQuality',
  'appStyle',
  'glowMode',
  'playerStyle',
  'wordByWordLyricsEnabled',
  'crossfadeDuration',
  'gaplessPlaybackEnabled',
  'autoResumePlaybackEnabled',
  'pauseOnHeadphoneDisconnect',
  'pauseOnVolumeZero',
  'resumeOnVolumeRaise',
  'remoteStreamFallbackEnabled',
  'crossSourceFallbackEnabled',
  'playerMeshBackgroundEnabled',
  'saveSearchHistoryEnabled',
  'searchQueueMode',
  'musicVideoEnabled',
  'canvasEnabled',
  'canvasWifiOnly',
  'smartCacheEnabled',
  'cacheLimitMb',
  'sponsorBlockSupport',
  'externalRecommendations',
  'playlistSortType',
  'offlineSortType',
  'streamingSource',
  'playNextSongAutomatically',
  'wrappedEnabled',
  'autoUpdateChecks',
};

/// Backup validation failure with a user-facing [message].
class SyncBackupException implements Exception {
  const SyncBackupException(this.message, {this.newerVersion = false});

  final String message;
  final bool newerVersion;

  @override
  String toString() => message;
}

/// Converts Hive/plugin values into JSON-safe primitives.
///
/// Dates become UTC ISO-8601 strings and every map key becomes a string so the
/// result can be encoded by `jsonEncode` without failing on `DateTime`.
Object? toPlainJson(dynamic value) {
  if (value == null || value is String || value is bool) return value;
  if (value is num) return value.isFinite ? value : null;
  if (value is DateTime) return value.toUtc().toIso8601String();
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        entry.key.toString(): toPlainJson(entry.value),
    };
  }
  if (value is Iterable) return value.map(toPlainJson).toList();
  return value.toString();
}

/// [toPlainJson] for maps, always returning a mutable string-keyed map.
Map<String, dynamic> plainJsonMap(dynamic value) {
  final plain = toPlainJson(value);
  if (plain is Map) return Map<String, dynamic>.from(plain);
  return <String, dynamic>{};
}

/// Union of primitive lists, preserving order and dropping duplicates.
List<dynamic> mergePrimitiveLists(dynamic local, dynamic incoming) {
  final result = <dynamic>[];
  final seen = <String>{};
  for (final source in <dynamic>[local, incoming]) {
    if (source is! Iterable) continue;
    for (final item in source) {
      if (item == null) continue;
      if (seen.add(item.toString())) result.add(toPlainJson(item));
    }
  }
  return result;
}

/// Union of object lists by [idKey]. Local entries win over incoming ones.
List<dynamic> mergeObjectLists(dynamic local, dynamic incoming, String idKey) {
  final result = <dynamic>[];
  final seen = <String>{};
  for (final source in <dynamic>[local, incoming]) {
    if (source is! Iterable) continue;
    for (final item in source) {
      if (item is! Map) continue;
      final id = item[idKey]?.toString() ?? '';
      if (id.isEmpty) {
        result.add(toPlainJson(item));
        continue;
      }
      if (seen.add(id)) result.add(toPlainJson(item));
    }
  }
  return result;
}

/// Reads only portable, JSON-safe primitive settings from [settings].
Map<String, dynamic> extractPortableSettings(Map<dynamic, dynamic> settings) {
  final result = <String, dynamic>{};
  for (final key in kPortableSettingKeys) {
    if (!settings.containsKey(key)) continue;
    final value = toPlainJson(settings[key]);
    if (value is String || value is bool || value is num) {
      result[key] = value;
    }
  }
  return result;
}

/// Parses an epoch-millisecond timestamp or an ISO-8601 date string.
int? parseTimestampMs(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toInt();
  if (value is String) {
    final text = value.trim();
    if (text.isEmpty) return null;
    final asInt = int.tryParse(text);
    if (asInt != null) return asInt;
    return DateTime.tryParse(text)?.toUtc().millisecondsSinceEpoch;
  }
  return null;
}

/// Normalizes per-setting timestamps into a portable `key -> epoch ms` map.
Map<String, int> normalizeSettingTimestamps(dynamic raw) {
  final result = <String, int>{};
  if (raw is! Map) return result;
  for (final entry in raw.entries) {
    final key = entry.key?.toString();
    if (key == null || !kPortableSettingKeys.contains(key)) continue;
    final ms = parseTimestampMs(entry.value);
    if (ms != null) result[key] = ms;
  }
  return result;
}

/// Result of a last-write-wins settings merge.
class MergedSettings {
  const MergedSettings({required this.values, required this.updatedAt});

  final Map<String, dynamic> values;
  final Map<String, int> updatedAt;
}

/// Merges portable settings with last-write-wins semantics.
///
/// The side with the newer timestamp wins; ties keep the local value. Keys
/// present on only one side are kept as-is. Non-portable keys are ignored.
MergedSettings mergePortableSettings({
  required Map<String, dynamic> localValues,
  required Map<String, int> localUpdatedAt,
  required Map<String, dynamic> remoteValues,
  required Map<String, int> remoteUpdatedAt,
}) {
  final values = <String, dynamic>{};
  final updatedAt = <String, int>{};
  final keys = <String>{
    ...localValues.keys.where(kPortableSettingKeys.contains),
    ...remoteValues.keys.where(kPortableSettingKeys.contains),
  };

  for (final key in keys) {
    final hasLocal = localValues.containsKey(key);
    final hasRemote = remoteValues.containsKey(key);
    if (!hasRemote) {
      values[key] = localValues[key];
      updatedAt[key] = localUpdatedAt[key] ?? 0;
      continue;
    }
    if (!hasLocal) {
      values[key] = remoteValues[key];
      updatedAt[key] = remoteUpdatedAt[key] ?? 0;
      continue;
    }
    final localTs = localUpdatedAt[key] ?? 0;
    final remoteTs = remoteUpdatedAt[key] ?? 0;
    final remoteWins = remoteTs > localTs;
    values[key] = remoteWins ? remoteValues[key] : localValues[key];
    updatedAt[key] = remoteWins ? remoteTs : localTs;
  }

  return MergedSettings(values: values, updatedAt: updatedAt);
}

String? _stringValue(dynamic value) {
  if (value is String && value.trim().isNotEmpty) return value;
  if (value is num || value is bool) return value.toString();
  return null;
}

int _durationMsFromFlutter(dynamic raw) {
  if (raw is num) return (raw * 1000).round().clamp(0, 1 << 31);
  if (raw is String) {
    final seconds = num.tryParse(raw);
    if (seconds != null) {
      return (seconds * 1000).round().clamp(0, 1 << 31);
    }
  }
  return 0;
}

int _timestampMs(dynamic raw) {
  if (raw is DateTime) return raw.toUtc().millisecondsSinceEpoch;
  if (raw is num) return raw.toInt();
  if (raw is String) {
    return DateTime.tryParse(raw)?.toUtc().millisecondsSinceEpoch ?? 0;
  }
  return 0;
}

/// Converts a Flutter song map into the Android/Windows backup song shape.
Map<String, dynamic>? flutterSongToAndroid(dynamic rawSong) {
  if (rawSong is! Map) return null;
  final id = _stringValue(rawSong['ytid'] ?? rawSong['id']);
  final title = _stringValue(rawSong['title']);
  if (id == null || title == null) return null;
  final artist =
      _stringValue(
        rawSong['artist'] ?? rawSong['author'] ?? rawSong['videoAuthor'],
      ) ??
      '';
  final image = _stringValue(
    rawSong['image'] ??
        rawSong['thumbnail'] ??
        rawSong['thumbnailUrl'] ??
        rawSong['highResImage'] ??
        rawSong['lowResImage'],
  );
  final durationMs = _durationMsFromFlutter(rawSong['duration']);
  final result = <String, dynamic>{
    'source': 'YOUTUBE',
    'id': id,
    'title': title,
    'artist': artist,
    if (durationMs > 0) 'duration': durationMs,
    if (image != null) 'thumbnailUrl': image,
  };
  final album = _stringValue(rawSong['album']);
  if (album != null) result['album'] = album;
  final albumId = _stringValue(rawSong['albumId']);
  if (albumId != null) result['albumId'] = albumId;
  if (rawSong['releaseYear'] is num) {
    result['releaseYear'] = (rawSong['releaseYear'] as num).toInt();
  }
  if (rawSong['isUpload'] == true) result['isUpload'] = true;
  return result;
}

/// Converts an Android/Windows backup song into a Flutter song map.
Map<String, dynamic>? androidSongToFlutter(dynamic raw) {
  if (raw is! Map) return null;
  final id = _stringValue(raw['id'] ?? raw['ytid']);
  if (id == null) return null;
  final title = _stringValue(raw['title']) ?? id;
  final artist = _stringValue(raw['artist'] ?? raw['author']) ?? '';
  final image = _stringValue(raw['thumbnailUrl'] ?? raw['image']);
  final durationMs = raw['duration'] is num
      ? (raw['duration'] as num).toInt()
      : 0;
  final result = <String, dynamic>{
    'ytid': id,
    'title': title,
    'artist': artist,
    'artistId': '',
    'videoAuthor': artist,
    'image': image,
    'lowResImage': image,
    'highResImage': image,
    if (durationMs > 0) 'duration': durationMs ~/ 1000,
    'isLive': false,
    'source': 'ytmusic',
    'kind': 'song',
  };
  final album = _stringValue(raw['album']);
  if (album != null) result['album'] = album;
  final albumId = _stringValue(raw['albumId']);
  if (albumId != null) result['albumId'] = albumId;
  if (raw['releaseYear'] is num) {
    result['releaseYear'] = (raw['releaseYear'] as num).toInt();
  }
  if (raw['isUpload'] == true) result['isUpload'] = true;
  return result;
}

/// Converts a Flutter recently-played entry into an Android play history row.
Map<String, dynamic>? flutterPlayToAndroid(dynamic rawPlay) {
  if (rawPlay is! Map) return null;
  final song = flutterSongToAndroid(rawPlay);
  if (song == null) return null;
  final timestamp = _timestampMs(rawPlay['lastPlayed']);
  return <String, dynamic>{
    'source': 'YOUTUBE',
    'songId': song['id'],
    'title': song['title'],
    'artist': song['artist'] ?? '',
    if (song['duration'] != null) 'duration': song['duration'],
    'timestamp': timestamp > 0
        ? timestamp
        : DateTime.now().millisecondsSinceEpoch,
    if (song['thumbnailUrl'] != null) 'thumbnailUrl': song['thumbnailUrl'],
    if (song['albumId'] != null) 'albumId': song['albumId'],
    if (song['album'] != null) 'album': song['album'],
  };
}

/// Converts an Android play history row into a Flutter recently-played entry.
Map<String, dynamic>? androidPlayToFlutter(dynamic raw) {
  if (raw is! Map) return null;
  final id = _stringValue(raw['songId'] ?? raw['id'] ?? raw['ytid']);
  if (id == null) return null;
  final song = androidSongToFlutter(<String, dynamic>{
    ...Map<String, dynamic>.from(raw),
    'id': id,
  });
  if (song == null) return null;
  final timestamp = raw['timestamp'] is num
      ? (raw['timestamp'] as num).toInt()
      : 0;
  song['listeningCount'] = 1;
  song['lastPlayed'] = timestamp > 0
      ? DateTime.fromMillisecondsSinceEpoch(
          timestamp,
          isUtc: true,
        ).toIso8601String()
      : DateTime.now().toUtc().toIso8601String();
  return song;
}

/// Converts a Flutter custom playlist into the Windows backup playlist file.
Map<String, dynamic>? flutterPlaylistToAndroid(dynamic rawPlaylist) {
  if (rawPlaylist is! Map) return null;
  final title = _stringValue(rawPlaylist['title'] ?? rawPlaylist['name']);
  if (title == null) return null;
  final rawSongs = rawPlaylist['list'] ?? rawPlaylist['songs'];
  final songs = <Map<String, dynamic>>[];
  if (rawSongs is Iterable) {
    for (final item in rawSongs) {
      final song = flutterSongToAndroid(item);
      if (song != null) songs.add(song);
    }
  }
  final createdAt = rawPlaylist['createdAt'];
  return <String, dynamic>{
    'name': title,
    if (createdAt is num) 'createdAt': createdAt.toInt(),
    'songs': songs,
  };
}

/// Encodes saved/liked playlists as the typed preferences JSON string used by
/// the Windows backup reader.
String encodeSavedPlaylists(dynamic likedPlaylists) {
  final items = <Map<String, dynamic>>[];
  if (likedPlaylists is Iterable) {
    for (final raw in likedPlaylists) {
      if (raw is! Map) continue;
      final id = _stringValue(raw['ytid'] ?? raw['id']);
      final name = _stringValue(raw['title'] ?? raw['name']);
      if (id == null || name == null) continue;
      final uploader = _stringValue(
        raw['author'] ?? raw['artist'] ?? raw['uploader'],
      );
      final thumbnail = _stringValue(raw['image'] ?? raw['thumbnail']);
      items.add(<String, dynamic>{
        'id': id,
        'name': name,
        if (uploader != null) 'uploader': uploader,
        if (thumbnail != null) 'thumbnail': thumbnail,
        if (raw['releaseYear'] is num)
          'releaseYear': (raw['releaseYear'] as num).toInt(),
      });
    }
  }
  return jsonEncode(items);
}

/// Decodes saved playlists from a JSON string or list into Flutter maps.
List<dynamic> decodeSavedPlaylists(dynamic raw) {
  var source = raw;
  if (source is String) {
    try {
      source = jsonDecode(source);
    } catch (_) {
      return <dynamic>[];
    }
  }
  if (source is! Iterable) return <dynamic>[];
  final result = <dynamic>[];
  for (final item in source) {
    if (item is! Map) continue;
    final id = _stringValue(item['id']);
    final name = _stringValue(item['name']);
    if (id == null || name == null) continue;
    final uploader = _stringValue(item['uploader']) ?? '';
    final image = _stringValue(item['thumbnail']);
    final isAlbum = id.startsWith('MPREb');
    result.add(<String, dynamic>{
      'ytid': id,
      'title': name,
      'author': uploader,
      'artist': uploader,
      'image': image,
      'lowResImage': image,
      'highResImage': image,
      'source': isAlbum ? 'ytmusic' : 'user-youtube',
      'isAlbum': isAlbum,
      if (item['releaseYear'] is num)
        'releaseYear': (item['releaseYear'] as num).toInt(),
    });
  }
  return result;
}

String _safeFileName(String value) {
  final cleaned = value.replaceAll(RegExp('[^A-Za-z0-9._-]'), '_');
  return cleaned.isEmpty ? 'playlist' : cleaned;
}

/// Builds a FluentMusic backup zip readable by Windows `AndroidBackup.cs`.
///
/// The archive contains the standard `manifest.json`, `profiles.json`,
/// `profile-data.json`, `files/playlists/<id>.json` and `preferences.json`
/// entries plus a full-fidelity `fluentmusic-sync.json` snapshot for Flutter
/// round trips.
Uint8List encodeBackupZip(
  Map<String, dynamic> snapshot, {
  String appVersion = '',
  DateTime? now,
}) {
  final created = (now ?? DateTime.now()).toUtc();
  final archive = Archive();

  void addJson(String path, Object value, {bool pretty = false}) {
    final text = pretty
        ? const JsonEncoder.withIndent('  ').convert(value)
        : jsonEncode(value);
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  addJson('manifest.json', <String, dynamic>{
    'format': 'fluentmusic-backup',
    'formatVersion': 2,
    'createdAt': created.millisecondsSinceEpoch,
    'app': 'FluentMusic',
    if (appVersion.isNotEmpty) 'appVersion': appVersion,
  }, pretty: true);
  addJson('profiles.json', <String, dynamic>{'activeProfileId': 'default'});

  final liked = <dynamic>[];
  final rawLiked = snapshot['likedSongs'];
  if (rawLiked is Iterable) {
    for (final item in rawLiked) {
      final song = flutterSongToAndroid(item);
      if (song != null) liked.add(song);
    }
  }
  final history = <dynamic>[];
  final rawHistory = snapshot['recentlyPlayedSongs'];
  if (rawHistory is Iterable) {
    for (final item in rawHistory) {
      final play = flutterPlayToAndroid(item);
      if (play != null) history.add(play);
    }
  }
  addJson('profile-data.json', <String, dynamic>{
    'default': <String, dynamic>{
      'likedSongs': jsonEncode(liked),
      'playHistory': jsonEncode(history),
      'searchHistory': '',
    },
  });

  final rawPlaylists = snapshot['customPlaylists'];
  if (rawPlaylists is Iterable) {
    var index = 0;
    for (final raw in rawPlaylists) {
      final playlist = flutterPlaylistToAndroid(raw);
      if (playlist == null) continue;
      final rawId = raw is Map ? _stringValue(raw['ytid'] ?? raw['id']) : null;
      final safeId = _safeFileName(rawId ?? 'playlist-${index + 1}');
      index++;
      addJson('files/playlists/$safeId.json', playlist);
    }
  }

  addJson('preferences.json', <String, dynamic>{
    'saved_playlists': <String, dynamic>{
      'playlists': <String, dynamic>{
        'v': encodeSavedPlaylists(snapshot['likedPlaylists']),
      },
    },
  });

  addJson('fluentmusic-sync.json', toPlainJson(snapshot)!, pretty: true);
  return ZipEncoder().encodeBytes(archive);
}

String? _readText(List<int>? data) {
  if (data == null) return null;
  try {
    return utf8.decode(data);
  } catch (_) {
    return null;
  }
}

List<dynamic> _decodeJsonArray(String? text) {
  if (text == null || text.trim().isEmpty) return <dynamic>[];
  try {
    final decoded = jsonDecode(text);
    return decoded is Iterable ? decoded.toList() : <dynamic>[];
  } catch (_) {
    return <dynamic>[];
  }
}

/// Decodes a FluentMusic backup zip produced by Flutter, Android or Windows.
///
/// Throws [SyncBackupException] when the file is not a FluentMusic backup or
/// was written by a newer backup format version.
Map<String, dynamic> decodeBackupZip(List<int> bytes) {
  const maxEntryBytes = 32 << 20;
  const maxTotalBytes = 256 << 20;

  Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const SyncBackupException("This file isn't a FluentMusic backup.");
  }

  final files = <String, List<int>>{};
  var total = 0;
  for (final entry in archive) {
    if (!entry.isFile) continue;
    final data = entry.readBytes() ?? Uint8List(0);
    if (data.length > maxEntryBytes || (total += data.length) > maxTotalBytes) {
      throw const SyncBackupException("This file isn't a FluentMusic backup.");
    }
    files[entry.name] = data;
  }

  Map<String, dynamic>? readJson(String path) {
    final data = files[path];
    if (data == null) return null;
    try {
      final decoded = jsonDecode(utf8.decode(data));
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  final manifest = readJson('manifest.json');
  if (manifest == null) {
    throw const SyncBackupException("This file isn't a FluentMusic backup.");
  }
  final format = manifest['format']?.toString();
  if (format != 'fluentmusic-backup' && format != 'koda-backup') {
    throw const SyncBackupException("This file isn't a FluentMusic backup.");
  }
  final version = parseTimestampMs(manifest['formatVersion']) ?? 0;
  if (version > 2) {
    throw const SyncBackupException(
      'This backup was made by a newer version of FluentMusic than this one '
      'can read.',
      newerVersion: true,
    );
  }

  final fullSnapshot = readJson('fluentmusic-sync.json');
  if (fullSnapshot != null) {
    return <String, dynamic>{...fullSnapshot, 'version': kSyncSnapshotVersion};
  }

  final result = <String, dynamic>{
    'version': kSyncSnapshotVersion,
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
  };
  for (final key in kSyncStringListKeys) {
    result[key] = <dynamic>[];
  }
  for (final key in kSyncMapListKeys.keys) {
    result[key] = <dynamic>[];
  }
  result['settings'] = <String, dynamic>{};
  result['settingsUpdatedAt'] = <String, dynamic>{};

  String? likedText;
  String? historyText;
  if (version >= 2) {
    final profileData = readJson('profile-data.json');
    if (profileData != null && profileData.isNotEmpty) {
      final profiles = readJson('profiles.json');
      final active = profiles?['activeProfileId']?.toString();
      Map<String, dynamic>? profile;
      if (active != null && profileData[active] is Map) {
        profile = Map<String, dynamic>.from(profileData[active] as Map);
      } else if (profileData.values.first is Map) {
        profile = Map<String, dynamic>.from(profileData.values.first as Map);
      }
      likedText = profile?['likedSongs']?.toString();
      historyText = profile?['playHistory']?.toString();
    }
  } else {
    likedText = _readText(files['files/liked_songs_meta.json']);
    historyText = _readText(files['files/play_history.json']);
  }

  final likedSongs = <dynamic>[];
  for (final item in _decodeJsonArray(likedText)) {
    final song = androidSongToFlutter(item);
    if (song != null) likedSongs.add(song);
  }
  result['likedSongs'] = likedSongs;

  final recentlyPlayed = <dynamic>[];
  for (final item in _decodeJsonArray(historyText)) {
    final play = androidPlayToFlutter(item);
    if (play != null) recentlyPlayed.add(play);
  }
  result['recentlyPlayedSongs'] = recentlyPlayed;

  final customPlaylists = <Map<String, dynamic>>[];
  for (final entry in files.entries) {
    if (!entry.key.startsWith('files/playlists/') ||
        !entry.key.endsWith('.json')) {
      continue;
    }
    Map<String, dynamic>? playlist;
    try {
      final decoded = jsonDecode(utf8.decode(entry.value));
      if (decoded is Map) playlist = Map<String, dynamic>.from(decoded);
    } catch (_) {
      continue;
    }
    if (playlist == null) continue;
    final name = _stringValue(playlist['name']);
    if (name == null) continue;
    final id = entry.key.substring(
      'files/playlists/'.length,
      entry.key.length - '.json'.length,
    );
    final songs = <Map<String, dynamic>>[];
    final rawSongs = playlist['songs'];
    if (rawSongs is Iterable) {
      for (final item in rawSongs) {
        final song = androidSongToFlutter(item);
        if (song != null) songs.add(song);
      }
    }
    final createdAt = playlist['createdAt'];
    customPlaylists.add(<String, dynamic>{
      'ytid': id.isEmpty ? 'backup-${customPlaylists.length + 1}' : id,
      'title': name,
      'source': 'user-created',
      'list': songs,
      if (createdAt is num) 'createdAt': createdAt.toInt(),
    });
  }
  result['customPlaylists'] = customPlaylists;

  final preferences = readJson('preferences.json');
  final saved = preferences?['saved_playlists']?['playlists']?['v'];
  result['likedPlaylists'] = decodeSavedPlaylists(saved);
  return result;
}
