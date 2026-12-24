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
 *
 *     FluentMusic by jaypakash sahu
 *     https://github.com/ks3695602-sys/FluentMusic-Flutter
 */

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:musify/constants/version.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/services/account_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/sync/sync_schema.dart';

/// Result of a sync/export/import operation.
class SyncResult {
  const SyncResult(this.success, this.message);

  final bool success;
  final String message;
}

/// Local-first library + portable settings sync.
///
/// Everything is written to Hive first. Cloud sync merges the local snapshot
/// into a single Supabase row: library lists converge by union (local wins on
/// id collisions, deletions are not propagated) and portable settings converge
/// last-write-wins using per-setting device timestamps. Audio files, account
/// tokens, proxy config and device-local state never leave the device.
/// Export/import supports both the Flutter snapshot and the Windows-compatible
/// zip backup format.
class SyncService {
  SyncService._();

  static final SyncService instance = SyncService._();

  static const int snapshotVersion = kSyncSnapshotVersion;

  static const String _keySettingsSeen = 'syncSettingsSeen';
  static const String _keySettingsUpdatedAt = 'syncSettingsUpdatedAt';

  bool get isCloudReady =>
      CloudSyncConfig.isConfigured &&
      (accountService.session?.isCloud ?? false);

  bool get isPending =>
      Hive.box('settings').get('syncPending', defaultValue: false) == true;

  DateTime? get lastSyncedAt {
    final raw = Hive.box('settings').get('syncLastAt');
    if (raw is! String || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  bool get autoSyncEnabled =>
      Hive.box('settings').get('syncAutoEnabled', defaultValue: true) == true;

  Future<void> setAutoSyncEnabled(bool value) async {
    await Hive.box('settings').put('syncAutoEnabled', value);
  }

  /// Plain-JSON snapshot of the library plus portable settings and their
  /// device timestamps.
  Map<String, dynamic> buildSnapshot() {
    final box = Hive.box('user');
    final snapshot = <String, dynamic>{
      'version': snapshotVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
    };
    for (final key in kSyncStringListKeys) {
      snapshot[key] = toPlainJson(box.get(key, defaultValue: <dynamic>[]));
    }
    for (final key in kSyncMapListKeys.keys) {
      snapshot[key] = toPlainJson(box.get(key, defaultValue: <dynamic>[]));
    }
    final settings = _collectSettingsSnapshot();
    snapshot['settings'] = settings.values;
    snapshot['settingsUpdatedAt'] = settings.updatedAt;
    return snapshot;
  }

  /// Collects portable settings and refreshes timestamps for values changed
  /// since the last snapshot. Timestamps are persisted so exports, cloud sync
  /// and restarts keep the same last-write-wins history.
  MergedSettings _collectSettingsSnapshot() {
    final box = Hive.box('settings');
    final values = _portableSettingsFromBox(box);
    final rawSeen = box.get(_keySettingsSeen);
    final seen = <String, dynamic>{};
    if (rawSeen is Map) {
      for (final entry in rawSeen.entries) {
        final key = entry.key?.toString();
        if (key != null) seen[key] = toPlainJson(entry.value);
      }
    }
    final stored = _readTimestampMap(box.get(_keySettingsUpdatedAt));
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final updatedAt = <String, int>{};
    final nextSeen = <String, dynamic>{};
    var changed = false;

    for (final entry in values.entries) {
      final key = entry.key;
      final isChanged =
          !seen.containsKey(key) ||
          jsonEncode(seen[key]) != jsonEncode(entry.value);
      var timestamp = stored[key] ?? 0;
      if (isChanged) {
        timestamp = now;
        changed = true;
      }
      updatedAt[key] = timestamp;
      nextSeen[key] = entry.value;
    }

    if (changed || seen.length != nextSeen.length) {
      box.put(_keySettingsSeen, nextSeen).ignore();
      box.put(_keySettingsUpdatedAt, updatedAt).ignore();
    }
    return MergedSettings(values: values, updatedAt: updatedAt);
  }

  /// Merges a snapshot into Hive. Library lists union by id with local entries
  /// winning; portable settings use last-write-wins via timestamps. With
  /// [merge] false the snapshot replaces the local values (used by explicit
  /// "restore from file" when the user wants an exact copy).
  Future<void> applySnapshot(
    Map<dynamic, dynamic> snapshot, {
    bool merge = true,
  }) async {
    final box = Hive.box('user');

    for (final key in kSyncStringListKeys) {
      final local = box.get(key, defaultValue: <dynamic>[]);
      final incoming = snapshot[key];
      final next = merge
          ? mergePrimitiveLists(local, incoming)
          : toPlainJson(incoming) ?? <dynamic>[];
      await box.put(key, next);
    }

    for (final entry in kSyncMapListKeys.entries) {
      final local = box.get(entry.key, defaultValue: <dynamic>[]);
      final incoming = snapshot[entry.key];
      final next = merge
          ? mergeObjectLists(local, incoming, entry.value)
          : toPlainJson(incoming) ?? <dynamic>[];
      await box.put(entry.key, next);
    }

    await _applySettingsSnapshot(snapshot, merge: merge);

    reloadSongLibraryStateFromStorage();
    reloadPlaylistLibraryStateFromStorage();
  }

  Future<void> _applySettingsSnapshot(
    Map<dynamic, dynamic> snapshot, {
    required bool merge,
  }) async {
    final rawSettings = snapshot['settings'];
    if (rawSettings is! Map || rawSettings.isEmpty) return;
    final remoteValues = extractPortableSettings(rawSettings);
    if (remoteValues.isEmpty) return;

    final box = Hive.box('settings');
    final rawTs = snapshot['settingsUpdatedAt'];
    final remoteTimestamps = normalizeSettingTimestamps(rawTs);

    if (!merge) {
      for (final entry in remoteValues.entries) {
        await box.put(entry.key, entry.value);
      }
      await box.put(_keySettingsUpdatedAt, remoteTimestamps);
      await box.put(_keySettingsSeen, remoteValues);
      reloadSettingsFromStorage();
      return;
    }

    final localValues = _portableSettingsFromBox(box);
    final localTimestamps = _readTimestampMap(box.get(_keySettingsUpdatedAt));
    final merged = mergePortableSettings(
      localValues: localValues,
      localUpdatedAt: localTimestamps,
      remoteValues: remoteValues,
      remoteUpdatedAt: remoteTimestamps,
    );

    for (final entry in merged.values.entries) {
      final localPlain = toPlainJson(box.get(entry.key));
      if (!box.containsKey(entry.key) ||
          jsonEncode(localPlain) != jsonEncode(entry.value)) {
        await box.put(entry.key, entry.value);
      }
    }
    await box.put(_keySettingsUpdatedAt, merged.updatedAt);
    await box.put(_keySettingsSeen, merged.values);
    reloadSettingsFromStorage();
  }

  Map<String, dynamic> _portableSettingsFromBox(Box box) {
    return extractPortableSettings(<dynamic, dynamic>{
      for (final key in kPortableSettingKeys)
        if (box.containsKey(key)) key: box.get(key),
    });
  }

  Map<String, int> _readTimestampMap(dynamic raw) {
    final result = <String, int>{};
    if (raw is! Map) return result;
    for (final entry in raw.entries) {
      final key = entry.key?.toString();
      final value = parseTimestampMs(entry.value);
      if (key != null && value != null) result[key] = value;
    }
    return result;
  }

  /// Merges remote → local, then uploads the merged snapshot.
  Future<SyncResult> syncNow() async {
    final session = accountService.session;
    if (session == null) {
      return const SyncResult(false, 'Sign in to sync your library');
    }
    if (session.isLocal) {
      return const SyncResult(
        false,
        'Local profile · cloud sync needs an account',
      );
    }
    if (!CloudSyncConfig.isConfigured) {
      return const SyncResult(false, 'Cloud sync is not configured');
    }

    final token = await accountService.validAccessToken();
    if (token == null || token.isEmpty) {
      return const SyncResult(false, 'Session expired · sign in again');
    }

    final settings = Hive.box('settings');
    await settings.put('syncPending', true);
    try {
      final remote = await _pull(token, session.userId);
      if (remote != null) {
        await applySnapshot(remote);
      }

      final merged = buildSnapshot();
      await _push(token, session.userId, merged);

      await settings.put(
        'syncLastAt',
        DateTime.now().toUtc().toIso8601String(),
      );
      await settings.put('syncPending', false);
      return const SyncResult(true, 'Library synced');
    } on TimeoutException {
      return const SyncResult(false, 'Sync timed out · will retry later');
    } catch (e, stackTrace) {
      logger.log('Cloud sync failed', error: e, stackTrace: stackTrace);
      return SyncResult(false, 'Sync failed: $e');
    }
  }

  /// Fire-and-forget launch sync. Never throws into the UI.
  Future<void> autoSyncOnLaunch() async {
    if (!autoSyncEnabled || !isCloudReady) return;
    try {
      await syncNow();
    } catch (e, stackTrace) {
      logger.log('Auto sync failed', error: e, stackTrace: stackTrace);
    }
  }

  Future<SyncResult> exportSnapshot() async {
    try {
      final bytes = encodeBackupZip(buildSnapshot(), appVersion: appVersion);
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final path = await FilePicker.saveFile(
        fileName: 'fluentmusic-backup-$stamp.zip',
        type: FileType.custom,
        allowedExtensions: <String>['zip'],
        bytes: bytes,
      );
      if (path == null) {
        return const SyncResult(false, 'Export cancelled');
      }
      return const SyncResult(true, 'Backup exported');
    } catch (e, stackTrace) {
      logger.log('Snapshot export failed', error: e, stackTrace: stackTrace);
      return SyncResult(false, 'Export failed: $e');
    }
  }

  Future<SyncResult> importSnapshot() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: <String>['zip', 'json'],
      );
      if (files.isEmpty) {
        return const SyncResult(false, 'Import cancelled');
      }
      final bytes = await files.single.readAsBytes();
      final Map<dynamic, dynamic> decoded;
      if (_looksLikeZip(bytes)) {
        decoded = decodeBackupZip(bytes);
      } else {
        final jsonDecoded = jsonDecode(utf8.decode(bytes));
        if (jsonDecoded is! Map) {
          return const SyncResult(false, 'Not a FluentMusic backup');
        }
        decoded = jsonDecoded;
      }
      await applySnapshot(decoded);
      return const SyncResult(true, 'Backup imported');
    } on SyncBackupException catch (e) {
      return SyncResult(false, e.message);
    } catch (e, stackTrace) {
      logger.log('Snapshot import failed', error: e, stackTrace: stackTrace);
      return SyncResult(false, 'Import failed: $e');
    }
  }

  bool _looksLikeZip(List<int> bytes) {
    if (bytes.length < 4) return false;
    return bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        (bytes[2] == 0x03 || bytes[2] == 0x05 || bytes[2] == 0x07);
  }

  Map<String, String> _headers(String token, {bool json = false}) {
    return <String, String>{
      'apikey': CloudSyncConfig.supabaseAnonKey,
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
      if (json) 'Content-Type': 'application/json',
    };
  }

  Future<Map<String, dynamic>?> _pull(String token, String userId) async {
    final uri = Uri.parse(
      '${CloudSyncConfig.restBase}/user_sync'
      '?user_id=eq.${Uri.encodeComponent(userId)}'
      '&select=payload',
    );
    final response = await http
        .get(uri, headers: _headers(token))
        .timeout(const Duration(seconds: 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'Pull failed (HTTP ${response.statusCode}): ${response.body}',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is List && decoded.isNotEmpty) {
      final row = decoded.first;
      if (row is Map && row['payload'] is Map) {
        return Map<String, dynamic>.from(row['payload'] as Map);
      }
    }
    return null;
  }

  Future<void> _push(
    String token,
    String userId,
    Map<String, dynamic> snapshot,
  ) async {
    final uri = Uri.parse('${CloudSyncConfig.restBase}/user_sync');
    final response = await http
        .post(
          uri,
          headers: <String, String>{
            ..._headers(token, json: true),
            'Prefer': 'resolution=merge-duplicates,return=minimal',
          },
          body: jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'user_id': userId,
              'payload': snapshot,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
          ]),
        )
        .timeout(const Duration(seconds: 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'Push failed (HTTP ${response.statusCode}): ${response.body}',
      );
    }
  }
}

final syncService = SyncService.instance;
