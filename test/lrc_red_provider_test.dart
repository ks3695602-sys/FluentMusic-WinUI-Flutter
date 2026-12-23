/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/services/lyrics/lrc_red_provider.dart';
import 'package:musify/services/lyrics_manager.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _body(String body, [int status = 200]) => http.Response.bytes(
  utf8.encode(body),
  status,
  headers: {'content-type': 'text/plain; charset=utf-8'},
);

const _track = TrackInfo(
  title: 'Song',
  artist: 'Artist',
  duration: Duration(seconds: 200),
);

const _ttml =
    '<tt xmlns="http://www.w3.org/ns/ttml"><body><div>'
    '<p begin="00:00:01.000" end="00:00:03.000">Hello world</p>'
    '<p begin="00:00:04.000" end="00:00:06.000">Second line</p>'
    '</div></body></tt>';

void main() {
  group('fetchFromLrcRed', () {
    test('resolves the best Deezer match and parses TTML', () async {
      final trackRequests = <String>[];
      final lyricRequests = <String>[];
      final client = MockClient((request) async {
        if (request.url.host == 'api.deezer.com' &&
            request.url.path == '/search') {
          expect(request.url.queryParameters['limit'], '5');
          expect(
            request.url.queryParameters['q'],
            'artist:"Artist" track:"Song"',
          );
          return _json({
            'data': [
              {
                'id': 1,
                'title': 'Song (Live)',
                'artist': {'name': 'Artist'},
                'duration': 260,
              },
              {
                'id': 2,
                'title': 'Song',
                'artist': {'name': 'Artist'},
                'duration': 201,
              },
              {
                'id': 3,
                'title': 'Other Song',
                'artist': {'name': 'Nobody'},
                'duration': 40,
              },
            ],
          });
        }
        if (request.url.host == 'api.deezer.com' &&
            request.url.path.startsWith('/track/')) {
          trackRequests.add(request.url.path);
          return _json({'id': 2, 'isrc': 'usabc1234567'});
        }
        if (request.url.host == 'lrc.red') {
          lyricRequests.add(request.url.path);
          if (request.url.path == '/s/USABC1234567.ttml') {
            return _body(_ttml);
          }
          return _body('', 404);
        }
        fail('Unexpected request ${request.url}');
      });

      final lyrics = await fetchFromLrcRed(_track, client: client);

      expect(lyrics, isNotNull);
      expect(lyrics!.source, 'lrc.red');
      expect(lyrics.isSynced, isTrue);
      expect(lyrics.synced!.length, 2);
      expect(lyrics.synced!.first.start, const Duration(seconds: 1));
      expect(lyrics.synced!.first.text, 'Hello world');
      expect(trackRequests, ['/track/2']);
      expect(lyricRequests, ['/s/USABC1234567.ttml']);
    });

    test('falls back to line-synced LRC when TTML is missing', () async {
      final lyricRequests = <String>[];
      final client = MockClient((request) async {
        if (request.url.host == 'api.deezer.com' &&
            request.url.path == '/search') {
          return _json({
            'data': [
              {
                'id': 7,
                'title': 'Song',
                'artist': {'name': 'Artist'},
                'duration': 200,
              },
            ],
          });
        }
        if (request.url.host == 'api.deezer.com' &&
            request.url.path == '/track/7') {
          return _json({'isrc': 'INABC1234567'});
        }
        if (request.url.host == 'lrc.red') {
          lyricRequests.add(request.url.path);
          if (request.url.path == '/s/INABC1234567.lrc') {
            return _body('[00:01.00]hello\n[00:05.00]world');
          }
          return _body('not found', 404);
        }
        fail('Unexpected request ${request.url}');
      });

      final lyrics = await fetchFromLrcRed(_track, client: client);

      expect(lyrics, isNotNull);
      expect(lyrics!.source, 'lrc.red');
      expect(lyrics.isSynced, isTrue);
      expect(lyrics.synced!.map((line) => line.text), ['hello', 'world']);
      expect(lyricRequests, ['/s/INABC1234567.ttml', '/s/INABC1234567.lrc']);
    });

    test('returns null when no Deezer match is convincing', () async {
      final requestedPaths = <String>[];
      final client = MockClient((request) async {
        requestedPaths.add(request.url.path);
        if (request.url.host == 'api.deezer.com') {
          return _json({
            'data': [
              {
                'id': 9,
                'title': 'Completely Different',
                'artist': {'name': 'Nobody'},
                'duration': 50,
              },
            ],
          });
        }
        fail('Lyrics should not be requested without an ISRC');
      });

      expect(await fetchFromLrcRed(_track, client: client), isNull);
      expect(requestedPaths, ['/search']);
    });

    test('ignores malformed ISRC values', () async {
      final lyricRequests = <String>[];
      final client = MockClient((request) async {
        if (request.url.host == 'api.deezer.com' &&
            request.url.path == '/search') {
          return _json({
            'data': [
              {
                'id': 4,
                'title': 'Song',
                'artist': {'name': 'Artist'},
                'duration': 200,
              },
            ],
          });
        }
        if (request.url.host == 'api.deezer.com' &&
            request.url.path == '/track/4') {
          return _json({'isrc': 'BAD'});
        }
        if (request.url.host == 'lrc.red') {
          lyricRequests.add(request.url.path);
          return _body('', 404);
        }
        fail('Unexpected request ${request.url}');
      });

      expect(await fetchFromLrcRed(_track, client: client), isNull);
      expect(lyricRequests, isEmpty);
    });

    test('requires both a title and an artist', () async {
      final client = MockClient((request) async {
        fail('No request should be made for an empty track');
      });
      expect(
        await fetchFromLrcRed(
          const TrackInfo(title: '', artist: 'Artist'),
          client: client,
        ),
        isNull,
      );
      expect(
        await fetchFromLrcRed(
          const TrackInfo(title: 'Song', artist: ''),
          client: client,
        ),
        isNull,
      );
    });
  });

  group('LyricsManager lrc.red provider', () {
    setUp(LyricsManager.clearCache);

    test('returns lrc.red lyrics when selected', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'api.deezer.com' &&
            request.url.path == '/search') {
          return _json({
            'data': [
              {
                'id': 5,
                'title': 'Song',
                'artist': {'name': 'Artist'},
                'duration': 200,
              },
            ],
          });
        }
        if (request.url.host == 'api.deezer.com' &&
            request.url.path == '/track/5') {
          return _json({'isrc': 'GBABC1234567'});
        }
        if (request.url.host == 'lrc.red' &&
            request.url.path == '/s/GBABC1234567.ttml') {
          return _body(_ttml);
        }
        return _body('', 404);
      });

      final result = await LyricsManager(
        client: client,
        providers: const [LyricsProvider.lrcRed],
      ).fetchLyricsResult(_track);

      expect(result, isNotNull);
      expect(result!.source, 'lrc.red');
      expect(result.isSynced, isTrue);
      expect(result.synced!.length, 2);
    });
  });
}
