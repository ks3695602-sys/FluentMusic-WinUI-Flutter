/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

/// How often the app checks GitHub Releases while it is open and online.
const Duration kUpdateCheckInterval = Duration(minutes: 2);

/// Cache lifetime for a release check result. Matching the check cadence means
/// each periodic check reaches GitHub instead of re-reading a stale result.
const Duration kUpdateCacheTtl = kUpdateCheckInterval;

/// Minimum gap between in-app prompts for the same release version.
const Duration kUpdatePromptCooldown = Duration(hours: 24);

/// Debounce for app-open and resume checks.
///
/// Returning to the app always checks immediately instead of waiting for the
/// 2-minute periodic timer, while this tiny gap collapses duplicate lifecycle
/// callbacks on cold start into a single request.
const Duration kUpdateOpenDebounce = Duration(seconds: 3);

/// Whether an automatic update check should run now.
///
/// Automatic checks only run when the user left them enabled, the device is
/// online, this is not an F-Droid build, and the app is in the foreground.
/// [lastAttemptAt] throttles attempts to one per [interval] so the periodic
/// timer does not re-check early.
bool shouldRunAutoUpdateCheck({
  required bool autoChecksEnabled,
  required bool offline,
  required bool fdroidBuild,
  required bool appResumed,
  DateTime? lastAttemptAt,
  DateTime? now,
  Duration interval = kUpdateCheckInterval,
}) {
  if (!autoChecksEnabled || offline || fdroidBuild || !appResumed) return false;
  if (lastAttemptAt == null) return true;
  final elapsed = (now ?? DateTime.now()).difference(lastAttemptAt);
  // A clock that moved backwards must not stall checks forever.
  return elapsed.isNegative || elapsed >= interval;
}

/// Whether an app-open or resume check should run now.
///
/// Unlike the periodic timer, this deliberately ignores the 2-minute throttle:
/// opening or returning to FluentMusic checks for a newer release right away,
/// with only [kUpdateOpenDebounce] to avoid back-to-back duplicate callbacks.
bool shouldRunOpenUpdateCheck({
  required bool autoChecksEnabled,
  required bool offline,
  required bool fdroidBuild,
  required bool appResumed,
  DateTime? lastAttemptAt,
  DateTime? now,
}) {
  return shouldRunAutoUpdateCheck(
    autoChecksEnabled: autoChecksEnabled,
    offline: offline,
    fdroidBuild: fdroidBuild,
    appResumed: appResumed,
    lastAttemptAt: lastAttemptAt,
    now: now,
    interval: kUpdateOpenDebounce,
  );
}
