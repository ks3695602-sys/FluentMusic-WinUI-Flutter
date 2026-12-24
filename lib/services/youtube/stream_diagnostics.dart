/*
 *     Copyright (C) 2026 Valeri Gokadze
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
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';

/// One rung of the streaming ladder, as it was actually tried.
class StreamAttempt {
  StreamAttempt({
    required this.songId,
    required this.client,
    required this.ok,
    required this.latencyMs,
    this.reason,
    this.usedTokens = false,
    this.probeBytes = 0,
  }) : at = DateTime.now();

  final DateTime at;
  final String songId;
  final String client;
  final bool ok;
  final int latencyMs;
  final String? reason;

  /// Whether the client asked with a BotGuard token.
  final bool usedTokens;

  /// Where the first-bytes probe read from, so a 1 MiB-boundary refusal is
  /// visible instead of guessed at.
  final int probeBytes;

  String get summary {
    final outcome = ok ? 'OK' : 'failed';
    final token = usedTokens ? ' · token' : '';
    final probe = probeBytes > 0 ? ' · probe @$probeBytes' : '';
    return '${client.padRight(18)} $outcome '
        '${latencyMs}ms$token$probe';
  }
}

/// The most recent attempts, newest first.
final streamDiagnostics = ValueNotifier<List<StreamAttempt>>(const []);

/// Safe player-load outcomes used to diagnose device-specific failures.
/// Raw exception text and stream URLs are deliberately never stored here.
class PlaybackLoadAttempt {
  PlaybackLoadAttempt({
    this.songId,
    required this.ok,
    required this.elapsedMs,
    required this.errorKind,
    this.stage = 'player_load',
    this.codec,
    this.container,
    this.bitrate,
    this.resolutionMs,
    this.sourceBuildMs,
  }) : at = DateTime.now();

  final DateTime at;
  final String? songId;
  final bool ok;
  final int elapsedMs;
  final String errorKind;
  final String stage;
  final String? codec;
  final String? container;
  final int? bitrate;

  /// Time spent turning the song into a stream URL, before the player load.
  final int? resolutionMs;

  /// Time spent building the audio source, before the player load.
  final int? sourceBuildMs;

  String get formatSummary => [
    if (codec != null && codec!.isNotEmpty) codec!,
    if (container != null && container!.isNotEmpty) container!,
    if (bitrate != null && bitrate! > 0) '${(bitrate! / 1000).round()} kbps',
  ].join(' · ');

  /// Stage timings for this load, empty when they were not recorded.
  String get timingSummary => [
    if (resolutionMs != null) 'resolve ${resolutionMs}ms',
    if (sourceBuildMs != null) 'build ${sourceBuildMs}ms',
  ].join(' · ');
}

final playbackLoadDiagnostics = ValueNotifier<List<PlaybackLoadAttempt>>(
  const [],
);

void recordPlaybackLoadAttempt(PlaybackLoadAttempt attempt) {
  final next = [attempt, ...playbackLoadDiagnostics.value];
  if (next.length > 40) next.removeRange(40, next.length);
  playbackLoadDiagnostics.value = List.unmodifiable(next);
}

String playbackLoadErrorKind(Object error) {
  final text = error.toString().toLowerCase();
  if (text.contains('timeout') || text.contains('timed out')) return 'timeout';
  if (text.contains('socket') ||
      text.contains('http') ||
      text.contains('network')) {
    return 'network';
  }
  if (text.contains('decoder') ||
      text.contains('codec') ||
      text.contains('format')) {
    return 'decoder/format';
  }
  if (text.contains('platformexception')) return 'platform';
  return 'other';
}

const _maxEntries = 80;

void recordStreamAttempt(StreamAttempt attempt) {
  final next = [attempt, ...streamDiagnostics.value];
  if (next.length > _maxEntries) next.removeRange(_maxEntries, next.length);
  streamDiagnostics.value = List.unmodifiable(next);
}

void clearStreamDiagnostics() {
  streamDiagnostics.value = const [];
  playbackLoadDiagnostics.value = const [];
}
