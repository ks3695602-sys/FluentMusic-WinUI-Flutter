/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

/// Hive settings key that records the user finished (or was excused from) the
/// first-run welcome setup.
const String kWelcomeCompletedKey = 'welcomeCompleted';

/// Hive settings key holding the welcome setup version that was completed.
const String kWelcomeVersionKey = 'welcomeVersion';

/// Current welcome setup version.
const int kWelcomeVersion = 1;

/// Settings written by existing installs when the user changed something.
///
/// A fresh install has an empty settings box, so none of these exist before
/// the welcome screen's own choices are persisted.
const Set<String> kExistingUserSettingKeys = <String>{
  'themeIndex',
  'languageCode',
  'accentColor',
  'useSystemColor',
  'audioQuality',
  'lyricsFontSize',
  'liquidGlassQuality',
  'appStyle',
  'glowMode',
  'musicVideoEnabled',
  'offlineMode',
  'syncedLyricsEnabled',
};

/// Whether this install should see the welcome/setup screen.
///
/// Existing users are never blocked by onboarding: if there is any existing
/// library data or persisted setting, [shouldShowWelcome] returns false and
/// the caller persists the completion flag.
bool shouldShowWelcome({
  required bool completed,
  required bool hasExistingData,
}) {
  return !completed && !hasExistingData;
}

/// Whether the given persisted state belongs to an install already in use.
bool hasExistingUserData({
  required Iterable<Object?> settingsKeys,
  required Iterable<Object?> libraryLists,
}) {
  for (final key in settingsKeys) {
    if (key is String && kExistingUserSettingKeys.contains(key)) return true;
  }
  for (final list in libraryLists) {
    if (list is Iterable && list.isNotEmpty) return true;
  }
  return false;
}
