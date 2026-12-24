/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;

import 'package:musify/constants/version.dart';
import 'package:musify/services/app_info.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/updates/update_cadence.dart';
import 'package:musify/services/updates/update_feed.dart';
import 'package:musify/services/updates/update_models.dart';

const String updateRepoOwner = appRepoOwner;
const String updateRepoName = appRepoName;
const String updateReleasesPage = appReleasesUrl;
const String updateHeroAsset =
    'assets/images/updates/fluentmusic-update-hero.webp';

const Duration _cacheTtl = kUpdateCacheTtl;
const Duration _promptCooldown = kUpdatePromptCooldown;

const String _keyCachedRelease = 'update_cached_release';
const String _keyCachedAt = 'update_cached_at';
const String _keyFeedEtag = 'update_feed_etag';
const String _keySkippedVersion = 'update_skipped_version';
const String _keyRemindAfter = 'update_remind_after';
const String _keyPromptedVersion = 'update_prompted_version';
const String _keyPromptedAt = 'update_prompted_at';
const String _keyAutoChecks = 'autoUpdateChecks';

/// GitHub Releases backed update service.
///
/// Checks use the public releases Atom feed with conditional (ETag) requests
/// instead of the anonymous REST API, so the 2-minute cadence cannot be
/// rate-limited (HTTP 403) on shared mobile/carrier IPs. Results are cached
/// for offline fallback and the update prompt is cooldown-limited per version.
class UpdateService {
  UpdateService._();

  static final UpdateService instance = UpdateService._();

  Box<dynamic>? get _box =>
      Hive.isBoxOpen('settings') ? Hive.box('settings') : null;

  Future<String> currentVersion() async {
    await AppInfo.load();
    return AppInfo.version;
  }

  bool get autoChecksEnabled {
    final value = _box?.get(_keyAutoChecks);
    return value is! bool || value;
  }

  Future<void> setAutoChecksEnabled(bool enabled) async {
    await _box?.put(_keyAutoChecks, enabled);
  }

  DateTime? get lastCheckedAt {
    final raw = _box?.get(_keyCachedAt)?.toString();
    return raw == null ? null : DateTime.tryParse(raw)?.toLocal();
  }

  String? get skippedVersion => _box?.get(_keySkippedVersion)?.toString();

  DateTime? get remindAfter {
    final raw = _box?.get(_keyRemindAfter)?.toString();
    return raw == null ? null : DateTime.tryParse(raw)?.toLocal();
  }

  Future<void> skipVersion(String version) async {
    await _box?.put(_keySkippedVersion, cleanVersion(version));
  }

  /// Clears a previous Skip/Remind-later once the user downloads [version]
  /// explicitly, so the ready-to-install update is not hidden by old choices.
  Future<void> clearDeferredFor(String version) async {
    final box = _box;
    if (box == null) return;
    if (skippedVersion == cleanVersion(version)) {
      await box.delete(_keySkippedVersion);
    }
    await box.delete(_keyRemindAfter);
  }

  Future<void> remindLater([Duration delay = const Duration(days: 1)]) async {
    await _box?.put(
      _keyRemindAfter,
      DateTime.now().add(delay).toIso8601String(),
    );
  }

  /// Whether a release should interrupt the user right now.
  bool shouldPrompt(UpdateCheckResult result) {
    if (!result.updateAvailable) return false;
    final skipped = skippedVersion;
    if (skipped != null && skipped == result.release.version) return false;
    final remind = remindAfter;
    if (remind != null && DateTime.now().isBefore(remind)) return false;
    final promptedVersion = _box?.get(_keyPromptedVersion)?.toString();
    final promptedAt = DateTime.tryParse(
      _box?.get(_keyPromptedAt)?.toString() ?? '',
    );
    if (promptedVersion == result.release.version &&
        promptedAt != null &&
        DateTime.now().difference(promptedAt) < _promptCooldown) {
      return false;
    }
    return true;
  }

  Future<void> markPrompted(String version) async {
    await _box?.put(_keyPromptedVersion, cleanVersion(version));
    await _box?.put(_keyPromptedAt, DateTime.now().toIso8601String());
  }

  /// Checks GitHub for a newer release. Set [force] for a manual check.
  /// Throws [UpdateCheckException] with a readable message on failure.
  Future<UpdateCheckResult> checkForUpdates({bool force = false}) async {
    final current = await currentVersion();
    final cached = _readCache(current);
    if (!force && cached != null) {
      final age = DateTime.now().difference(cached.checkedAt);
      if (age < _cacheTtl) {
        return _withCurrentVersion(cached, current, fromCache: true);
      }
    }

    if (offlineMode.value) {
      if (!force && cached != null) {
        return _withCurrentVersion(cached, current, fromCache: true);
      }
      throw const UpdateCheckException(
        'You are offline. Connect to the internet to check for updates.',
      );
    }

    final etag = cached == null ? null : _box?.get(_keyFeedEtag)?.toString();
    late final http.Response response;
    try {
      response = await _fetchFeed(etag: etag);
    } catch (_) {
      if (!force && cached != null) {
        return _withCurrentVersion(cached, current, fromCache: true);
      }
      throw const UpdateCheckException(
        'Could not reach GitHub. Check your connection and try again.',
      );
    }

    if (response.statusCode == 304 && cached != null) {
      final refreshed = UpdateCheckResult(
        currentVersion: current,
        release: cached.release,
        checkedAt: DateTime.now(),
        updateAvailable: compareVersions(cached.release.version, current) > 0,
      );
      await _writeCache(refreshed);
      return refreshed;
    }
    if (response.statusCode == 304) {
      throw const UpdateCheckException('GitHub returned an unexpected reply.');
    }
    if (response.statusCode == 404) {
      throw const UpdateCheckException(
        'No published release was found for this build.',
      );
    }
    if (response.statusCode == 403 || response.statusCode == 429) {
      throw const UpdateCheckException(
        'GitHub is rate-limiting update checks. Try again in a few minutes.',
      );
    }
    if (response.statusCode != 200) {
      throw UpdateCheckException(
        'GitHub returned HTTP ${response.statusCode}. Try again later.',
      );
    }

    final List<UpdateRelease> releases;
    try {
      releases = parseReleasesAtom(response.body);
    } catch (_) {
      throw const UpdateCheckException('GitHub returned an unexpected reply.');
    }

    final candidates = releases
        .where(isReleaseEligible)
        .toList(growable: false);
    if (candidates.isEmpty) {
      throw const UpdateCheckException(
        'No published release was found for this build.',
      );
    }

    // Pick the highest eligible version rather than trusting feed order alone,
    // so an interleaved Windows or older backport release can never win.
    final release = candidates.reduce((best, next) {
      final cmp = compareVersions(next.version, best.version);
      if (cmp != 0) return cmp > 0 ? next : best;
      final bestDate = best.publishedAt;
      final nextDate = next.publishedAt;
      if (bestDate == null || nextDate == null) return best;
      return nextDate.isAfter(bestDate) ? next : best;
    });

    final result = UpdateCheckResult(
      currentVersion: current,
      release: release,
      checkedAt: DateTime.now(),
      updateAvailable: compareVersions(release.version, current) > 0,
    );

    await _writeCache(result, etag: response.headers['etag']);
    return result;
  }

  /// Fetches the releases Atom feed with one quiet retry for transient network
  /// glitches or GitHub 5xx responses. Conditional GETs stay cheap because a
  /// matching feed answers with HTTP 304.
  Future<http.Response> _fetchFeed({String? etag}) async {
    const headers = {
      'Accept': 'application/atom+xml, application/xml;q=0.9, */*;q=0.8',
      'User-Agent': 'FluentMusic-Updater',
    };
    final requestHeaders = {
      ...headers,
      if (etag != null && etag.isNotEmpty) 'If-None-Match': etag,
    };
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await http
            .get(Uri.parse(updateReleasesFeed), headers: requestHeaders)
            .timeout(const Duration(seconds: 12));
        if (response.statusCode >= 500 && attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
          continue;
        }
        return response;
      } catch (error) {
        lastError = error;
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }
      }
    }
    throw lastError ?? Exception('Update feed request failed');
  }

  UpdateCheckResult? _readCache(String current) {
    final raw = _box?.get(_keyCachedRelease);
    final checkedRaw = _box?.get(_keyCachedAt)?.toString();
    if (raw is! Map || checkedRaw == null) return null;
    final checkedAt = DateTime.tryParse(checkedRaw);
    if (checkedAt == null) return null;
    try {
      final release = UpdateRelease.fromJson(Map<String, dynamic>.from(raw));
      return UpdateCheckResult(
        currentVersion: current,
        release: release,
        checkedAt: checkedAt,
        updateAvailable: compareVersions(release.version, current) > 0,
        fromCache: true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(UpdateCheckResult result, {String? etag}) async {
    final box = _box;
    if (box == null) return;
    await box.put(_keyCachedRelease, result.release.toJson());
    await box.put(_keyCachedAt, result.checkedAt.toIso8601String());
    if (etag != null && etag.isNotEmpty) {
      await box.put(_keyFeedEtag, etag);
    }
  }

  UpdateCheckResult _withCurrentVersion(
    UpdateCheckResult cached,
    String current, {
    required bool fromCache,
  }) {
    return UpdateCheckResult(
      currentVersion: current,
      release: cached.release,
      checkedAt: cached.checkedAt,
      updateAvailable: compareVersions(cached.release.version, current) > 0,
      fromCache: fromCache,
    );
  }
}
