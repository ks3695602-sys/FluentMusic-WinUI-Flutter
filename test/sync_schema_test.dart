/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/sync/sync_schema.dart';

void main() {
  final likedSong = <String, dynamic>{
    'ytid': 'dQw4w9WgXcQ',
    'title': 'Never Gonna Give You Up',
    'artist': 'Rick Astley',
    'duration': 213,
    'image': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
    'album': 'Whenever You Need Somebody',
    'albumId': 'MPREb_test',
    'releaseYear': 1987,
  };
  final recentSong = <String, dynamic>{
    ...likedSong,
    'listeningCount': 4,
    'lastPlayed': DateTime.utc(2026, 12, 20, 10, 30),
  };
  final playlist = <String, dynamic>{
    'ytid': 'custom_1',
    'title': 'Road Trip',
    'source': 'user-created',
    'createdAt': 1700000000000,
    'list': <Map<String, dynamic>>[likedSong],
  };
  final likedPlaylist = <String, dynamic>{
    'ytid': 'PL123',
    'title': 'Chill Mix',
    'author': 'Someone',
    'image': 'https://example.com/img.jpg',
  };

  Map<String, dynamic> snapshotFixture() => <String, dynamic>{
    'version': kSyncSnapshotVersion,
    'exportedAt': '2026-12-24T00:00:00.000Z',
    'playlists': <String>['PL123'],
    'pinnedPlaylistIds': <String>['custom_1'],
    'likedRadioStations': <String>[],
    'customPlaylists': <dynamic>[playlist],
    'likedPlaylists': <dynamic>[likedPlaylist],
    'likedSongs': <dynamic>[likedSong],
    'recentlyPlayedSongs': <dynamic>[recentSong],
    'playlistFolders': <dynamic>[],
    'settings': <String, dynamic>{
      'themeIndex': 2,
      'languageCode': 'hi',
      'lyricsFontSize': 30,
    },
    'settingsUpdatedAt': <String, int>{
      'themeIndex': 200,
      'languageCode': 150,
      'lyricsFontSize': 180,
    },
  };

  group('plain JSON helpers', () {
    test('converts dates and nested Hive-like maps safely', () {
      final plain = toPlainJson(<dynamic, dynamic>{
        'when': DateTime.utc(2026, 1, 2, 3, 4, 5),
        'nested': <dynamic>[
          <dynamic, dynamic>{1: DateTime.utc(2026)},
        ],
      });
      expect(
        (plain as Map<String, dynamic>)['when'],
        '2026-01-02T03:04:05.000Z',
      );
      expect(
        ((plain['nested'] as List).first as Map)['1'],
        '2026-01-01T00:00:00.000Z',
      );
      expect(() => jsonEncode(plain), returnsNormally);
    });
  });

  group('library merge rules', () {
    test('primitive lists union without duplicates and keep local order', () {
      final merged = mergePrimitiveLists(
        <String>['a', 'b'],
        <String>['b', 'c'],
      );
      expect(merged, <String>['a', 'b', 'c']);
    });

    test('object lists union by id and local entries win', () {
      final merged = mergeObjectLists(
        <dynamic>[
          <String, dynamic>{'ytid': 'one', 'title': 'Local title'},
        ],
        <dynamic>[
          <String, dynamic>{'ytid': 'one', 'title': 'Remote title'},
          <String, dynamic>{'ytid': 'two', 'title': 'Remote only'},
        ],
        'ytid',
      );
      expect(merged.length, 2);
      expect((merged.first as Map)['title'], 'Local title');
      expect((merged.last as Map)['title'], 'Remote only');
    });
  });

  group('portable settings', () {
    test('allowlist keeps only portable primitive settings', () {
      final values = extractPortableSettings(<dynamic, dynamic>{
        'themeIndex': 2,
        'languageCode': 'hi',
        'lyricsFontSize': 30.0,
        'autoUpdateChecks': false,
        'offlineMode': true,
        'useProxy': true,
        'authToken': 'secret',
        'nested': <String, dynamic>{'x': 1},
      });
      expect(values, <String, dynamic>{
        'themeIndex': 2,
        'languageCode': 'hi',
        'lyricsFontSize': 30.0,
        'autoUpdateChecks': false,
      });
    });

    test('merges with last-write-wins timestamps', () {
      final merged = mergePortableSettings(
        localValues: <String, dynamic>{
          'themeIndex': 1,
          'languageCode': 'en',
          'audioQuality': 'high',
          'lyricsOffsetMs': 0,
        },
        localUpdatedAt: <String, int>{
          'themeIndex': 100,
          'languageCode': 300,
          'audioQuality': 50,
          'lyricsOffsetMs': 100,
        },
        remoteValues: <String, dynamic>{
          'themeIndex': 2,
          'languageCode': 'fr',
          'lyricsFontSize': 24,
          'lyricsOffsetMs': 500,
        },
        remoteUpdatedAt: <String, int>{
          'themeIndex': 200,
          'languageCode': 200,
          'lyricsFontSize': 80,
          'lyricsOffsetMs': 150,
        },
      );
      // Remote is newer for themeIndex and lyricsOffsetMs.
      expect(merged.values['themeIndex'], 2);
      expect(merged.updatedAt['themeIndex'], 200);
      expect(merged.values['lyricsOffsetMs'], 500);
      expect(merged.updatedAt['lyricsOffsetMs'], 150);
      // Local is newer for languageCode; ties keep local.
      expect(merged.values['languageCode'], 'en');
      expect(merged.updatedAt['languageCode'], 300);
      // One-sided keys survive.
      expect(merged.values['audioQuality'], 'high');
      expect(merged.values['lyricsFontSize'], 24);
    });

    test('normalizes mixed timestamp formats and ignores unknown keys', () {
      final timestamps = normalizeSettingTimestamps(<dynamic, dynamic>{
        'themeIndex': 123,
        'languageCode': '2026-12-24T00:00:00.000Z',
        'unknownKey': 999,
        'lyricsFontSize': 'not-a-date',
      });
      expect(timestamps['themeIndex'], 123);
      expect(
        timestamps['languageCode'],
        DateTime.utc(2026, 12, 24).millisecondsSinceEpoch,
      );
      expect(timestamps.containsKey('unknownKey'), isFalse);
      expect(timestamps.containsKey('lyricsFontSize'), isFalse);
    });
  });

  group('backup zip', () {
    test('writes entries the Windows AndroidBackup reader expects', () {
      final bytes = encodeBackupZip(
        snapshotFixture(),
        appVersion: '1.5.7',
        now: DateTime.utc(2026, 12, 24),
      );
      final archive = ZipDecoder().decodeBytes(bytes);
      Map<String, dynamic> read(String name) {
        final file = archive.where((entry) => entry.name == name).first;
        return Map<String, dynamic>.from(
          jsonDecode(utf8.decode(file.readBytes()!)) as Map,
        );
      }

      final manifest = read('manifest.json');
      expect(manifest['format'], 'fluentmusic-backup');
      expect(manifest['formatVersion'], 2);
      expect(
        manifest['createdAt'],
        DateTime.utc(2026, 12, 24).millisecondsSinceEpoch,
      );
      expect(manifest['appVersion'], '1.5.7');
      expect(read('profiles.json')['activeProfileId'], 'default');

      final profile =
          read('profile-data.json')['default'] as Map<String, dynamic>;
      final liked = jsonDecode(profile['likedSongs'] as String) as List;
      expect(liked.single['source'], 'YOUTUBE');
      expect(liked.single['id'], 'dQw4w9WgXcQ');
      expect(liked.single['duration'], 213000);
      expect(liked.single['thumbnailUrl'], contains('ytimg.com'));

      final history = jsonDecode(profile['playHistory'] as String) as List;
      expect(history.single['songId'], 'dQw4w9WgXcQ');
      expect(
        history.single['timestamp'],
        DateTime.utc(2026, 12, 20, 10, 30).millisecondsSinceEpoch,
      );

      final playlistFile = read('files/playlists/custom_1.json');
      expect(playlistFile['name'], 'Road Trip');
      expect(playlistFile['createdAt'], 1700000000000);
      expect((playlistFile['songs'] as List).single['id'], 'dQw4w9WgXcQ');

      final preferences = read('preferences.json');
      final saved = jsonDecode(
        preferences['saved_playlists']['playlists']['v'] as String,
      ) as List;
      expect(saved.single['id'], 'PL123');
      expect(saved.single['name'], 'Chill Mix');
      expect(saved.single['uploader'], 'Someone');
    });

    test('round-trips the full Flutter snapshot', () {
      final bytes = encodeBackupZip(snapshotFixture());
      final decoded = decodeBackupZip(bytes);
      expect(decoded['version'], kSyncSnapshotVersion);
      expect(decoded['settings'], <String, dynamic>{
        'themeIndex': 2,
        'languageCode': 'hi',
        'lyricsFontSize': 30,
      });
      expect(decoded['settingsUpdatedAt'], <String, dynamic>{
        'themeIndex': 200,
        'languageCode': 150,
        'lyricsFontSize': 180,
      });
      expect((decoded['likedSongs'] as List).single['ytid'], 'dQw4w9WgXcQ');
      expect(((decoded['likedSongs'] as List).single as Map)['duration'], 213);
      expect((decoded['likedPlaylists'] as List).single['ytid'], 'PL123');
      expect(
        ((decoded['customPlaylists'] as List).single as Map)['title'],
        'Road Trip',
      );
      expect(
        ((decoded['recentlyPlayedSongs'] as List).single as Map)['lastPlayed'],
        '2026-12-20T10:30:00.000Z',
      );
    });

    test('decodes an Android/Windows backup without the Flutter entry', () {
      final archive = Archive();
      void addJson(String path, Object value) {
        final bytes = utf8.encode(jsonEncode(value));
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      }

      addJson('manifest.json', <String, dynamic>{
        'format': 'fluentmusic-backup',
        'formatVersion': 2,
        'createdAt': 123,
      });
      addJson('profiles.json', <String, dynamic>{'activeProfileId': 'default'});
      addJson('profile-data.json', <String, dynamic>{
        'default': <String, dynamic>{
          'likedSongs': jsonEncode(<dynamic>[
            <String, dynamic>{
              'source': 'YOUTUBE',
              'id': 'dQw4w9WgXcQ',
              'title': 'Song',
              'artist': 'Artist',
              'duration': 200000,
            },
          ]),
          'playHistory': jsonEncode(<dynamic>[
            <String, dynamic>{
              'source': 'YOUTUBE',
              'songId': 'dQw4w9WgXcQ',
              'title': 'Song',
              'artist': 'Artist',
              'duration': 200000,
              'timestamp': 1700000000000,
            },
          ]),
          'searchHistory': '',
        },
      });
      addJson('files/playlists/pl1.json', <String, dynamic>{
        'name': 'From Windows',
        'createdAt': 1700000000000,
        'songs': <dynamic>[
          <String, dynamic>{
            'source': 'YOUTUBE',
            'id': 'abc12345678',
            'title': 'Other',
            'artist': 'A',
            'duration': 61000,
          },
        ],
      });
      addJson('preferences.json', <String, dynamic>{
        'saved_playlists': <String, dynamic>{
          'playlists': <String, dynamic>{
            'v': jsonEncode(<dynamic>[
              <String, dynamic>{
                'id': 'MPREb_album',
                'name': 'Album',
                'uploader': 'U',
                'thumbnail': 'https://x/y.jpg',
                'releaseYear': 2020,
              },
              <String, dynamic>{'id': 'PLxyz', 'name': 'List', 'uploader': 'V'},
            ]),
          },
        },
      });

      final decoded = decodeBackupZip(ZipEncoder().encodeBytes(archive));
      expect(decoded['version'], kSyncSnapshotVersion);
      final liked = (decoded['likedSongs'] as List).single as Map;
      expect(liked['ytid'], 'dQw4w9WgXcQ');
      expect(liked['duration'], 200);
      expect(liked['source'], 'ytmusic');
      final recent = (decoded['recentlyPlayedSongs'] as List).single as Map;
      expect(recent['ytid'], 'dQw4w9WgXcQ');
      expect(recent['listeningCount'], 1);
      expect(recent['lastPlayed'], isA<String>());
      final custom = (decoded['customPlaylists'] as List).single as Map;
      expect(custom['ytid'], 'pl1');
      expect(custom['title'], 'From Windows');
      expect((custom['list'] as List).single['ytid'], 'abc12345678');
      final saved = decoded['likedPlaylists'] as List;
      expect(saved.length, 2);
      expect(saved.first['isAlbum'], isTrue);
      expect(saved.first['ytid'], 'MPREb_album');
      expect(saved.last['ytid'], 'PLxyz');
      expect(saved.last['isAlbum'], isFalse);
    });

    test('decodes legacy koda-backup v1 files', () {
      final archive = Archive();
      void addJson(String path, Object value) {
        final bytes = utf8.encode(jsonEncode(value));
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      }

      addJson('manifest.json', <String, dynamic>{
        'format': 'koda-backup',
        'formatVersion': 1,
      });
      addJson('files/liked_songs_meta.json', <dynamic>[
        <String, dynamic>{
          'source': 'YOUTUBE',
          'id': 'dQw4w9WgXcQ',
          'title': 'Legacy',
          'artist': 'Old',
          'duration': 120000,
        },
      ]);
      addJson('files/play_history.json', <dynamic>[
        <String, dynamic>{
          'source': 'YOUTUBE',
          'songId': 'dQw4w9WgXcQ',
          'title': 'Legacy',
          'timestamp': 1700000000000,
        },
      ]);

      final decoded = decodeBackupZip(ZipEncoder().encodeBytes(archive));
      expect((decoded['likedSongs'] as List).single['title'], 'Legacy');
      expect(
        (decoded['recentlyPlayedSongs'] as List).single['ytid'],
        'dQw4w9WgXcQ',
      );
    });

    test('rejects non-backups, unknown formats and newer versions', () {
      expect(
        () => decodeBackupZip(utf8.encode('not a zip')),
        throwsA(
          isA<SyncBackupException>().having(
            (e) => e.message,
            'message',
            "This file isn't a FluentMusic backup.",
          ),
        ),
      );

      Archive manifestZip(String format, int version) {
        final archive = Archive();
        final bytes = utf8.encode(
          jsonEncode(<String, dynamic>{
            'format': format,
            'formatVersion': version,
          }),
        );
        archive.addFile(ArchiveFile('manifest.json', bytes.length, bytes));
        return archive;
      }

      expect(
        () => decodeBackupZip(
          ZipEncoder().encodeBytes(manifestZip('other-app', 1)),
        ),
        throwsA(isA<SyncBackupException>()),
      );
      expect(
        () => decodeBackupZip(
          ZipEncoder().encodeBytes(manifestZip('fluentmusic-backup', 3)),
        ),
        throwsA(
          isA<SyncBackupException>().having(
            (e) => e.newerVersion,
            'newerVersion',
            isTrue,
          ),
        ),
      );
    });
  });
}
