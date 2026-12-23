import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:musify/mornye_player/models/theme_settings.dart';
import 'package:musify/services/settings_manager.dart' show lyricsOffsetMs;

/// The key a song's own lyric timing offset is kept under: its title and
/// artist, trimmed and lowercased. Empty for a song without a title.
String songLyricsOffsetKey(String? title, String? artist) {
  final name = (title ?? '').trim().toLowerCase();
  if (name.isEmpty) return '';
  final by = (artist ?? '').trim().toLowerCase();
  return by.isEmpty ? name : '$name\u0000$by';
}

/// [songLyricsOffsetKey] of [item], or empty without one.
String songLyricsOffsetKeyOf(MediaItem? item) =>
    item == null ? '' : songLyricsOffsetKey(item.title, item.artist);

/// One song's own offset and when it was last set on this device.
@immutable
class SongLyricsOffset {
  const SongLyricsOffset(this.offsetMs, this.editedMs);

  final int offsetMs;
  final int editedMs;

  @override
  bool operator ==(Object other) =>
      other is SongLyricsOffset &&
      other.offsetMs == offsetMs &&
      other.editedMs == editedMs;

  @override
  int get hashCode => Object.hash(offsetMs, editedMs);
}

/// The settings key the per-song map is stored under.
const String kSongLyricsOffsetsKey = 'songLyricsOffsets';

Map<String, SongLyricsOffset> _readSongLyricsOffsets() {
  final raw = Hive.box('settings').get(kSongLyricsOffsetsKey);
  if (raw is! Map) return const <String, SongLyricsOffset>{};
  final offsets = <String, SongLyricsOffset>{};
  for (final entry in raw.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key is! String || key.isEmpty || value is! Map) continue;
    final offsetMs = value['offsetMs'];
    if (offsetMs is! num || !offsetMs.isFinite) continue;
    final editedMs = value['editedMs'];
    offsets[key] = SongLyricsOffset(
      normalizeLyricsOffsetMs(offsetMs),
      editedMs is num && editedMs.isFinite ? editedMs.toInt() : 0,
    );
  }
  return offsets;
}

Future<void> _writeSongLyricsOffsets(Map<String, SongLyricsOffset> offsets) =>
    Hive.box('settings').put(kSongLyricsOffsetsKey, <String, dynamic>{
      for (final entry in offsets.entries)
        entry.key: <String, dynamic>{
          'offsetMs': entry.value.offsetMs,
          'editedMs': entry.value.editedMs,
        },
    });

/// Per-song lyric offsets, persisted in the settings box so a correction
/// survives restarts.
class SongLyricsOffsetsNotifier
    extends Notifier<Map<String, SongLyricsOffset>> {
  @override
  Map<String, SongLyricsOffset> build() => _readSongLyricsOffsets();

  /// Stores [offsetMs] for [key]; zero removes the song's own correction.
  void setOffset(String key, int offsetMs) {
    if (key.isEmpty) return;
    final normalized = normalizeLyricsOffsetMs(offsetMs);
    final next = Map<String, SongLyricsOffset>.from(state);
    if (normalized == 0) {
      if (next.remove(key) == null) return;
    } else {
      next[key] = SongLyricsOffset(
        normalized,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    state = next;
    unawaited(_writeSongLyricsOffsets(next));
  }

  /// Drops the song's own correction, leaving the app-wide offset.
  void reset(String key) => setOffset(key, 0);
}

final songLyricsOffsetsProvider =
    NotifierProvider<SongLyricsOffsetsNotifier, Map<String, SongLyricsOffset>>(
      SongLyricsOffsetsNotifier.new,
    );

/// The app-wide offset as a provider, bridged to the [lyricsOffsetMs] value
/// notifier the older lyrics screens still use.
class AppLyricsOffsetNotifier extends Notifier<int> {
  @override
  int build() {
    final source = lyricsOffsetMs;
    void sync() {
      if (state != source.value) state = source.value;
    }

    source.addListener(sync);
    ref.onDispose(() => source.removeListener(sync));
    return source.value;
  }

  /// Applies [value] to every song and persists it as the app default.
  void setOffset(int value) {
    final normalized = normalizeLyricsOffsetMs(value);
    if (lyricsOffsetMs.value != normalized) {
      lyricsOffsetMs.value = normalized;
    } else if (state != normalized) {
      state = normalized;
    }
    unawaited(Hive.box('settings').put('lyricsOffsetMs', normalized));
  }

  void reset() => setOffset(0);
}

final appLyricsOffsetProvider = NotifierProvider<AppLyricsOffsetNotifier, int>(
  AppLyricsOffsetNotifier.new,
);

/// The song's own offset under `key`, 0 for none.
final songLyricsOffsetMsProvider = Provider.autoDispose.family<int, String>(
  (ref, key) => ref.watch(
    songLyricsOffsetsProvider.select((offsets) => offsets[key]?.offsetMs ?? 0),
  ),
);

/// The offset synced lyrics of the song under `key` are drawn with: the
/// app-wide offset plus the song's own.
final lyricsOffsetMsForSongProvider = Provider.autoDispose.family<int, String>(
  (ref, key) =>
      ref.watch(appLyricsOffsetProvider) +
      ref.watch(songLyricsOffsetMsProvider(key)),
);
