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

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:musify/mornye_player/models/player_background_mode.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/screens/user_songs_page.dart';
import 'package:musify/services/lyrics/lyrics_font_size.dart';
import 'package:musify/theme/glass_config_controller.dart';
import 'package:musify/theme/player_style.dart';
import 'package:musify/utilities/language_utils.dart';

// Preferences

final shouldWeCheckUpdates = ValueNotifier<bool?>(
  Hive.box('settings').get('shouldWeCheckUpdates', defaultValue: null),
);

final playNextSongAutomatically = ValueNotifier<bool>(
  Hive.box('settings').get('playNextSongAutomatically', defaultValue: false),
);

final useSystemColor = ValueNotifier<bool>(
  Hive.box('settings').get('useSystemColor', defaultValue: false),
);

final usePureBlackColor = ValueNotifier<bool>(
  Hive.box('settings').get('usePureBlackColor', defaultValue: true),
);

final offlineMode = ValueNotifier<bool>(
  Hive.box('settings').get('offlineMode', defaultValue: false),
);

final wrappedEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('wrappedEnabled', defaultValue: true),
);

final sponsorBlockSupport = ValueNotifier<bool>(
  Hive.box('settings').get('sponsorBlockSupport', defaultValue: false),
);

final externalRecommendations = ValueNotifier<bool>(
  Hive.box('settings').get('externalRecommendations', defaultValue: false),
);

final useProxy = ValueNotifier<bool>(
  Hive.box('settings').get('useProxy', defaultValue: false),
);

final audioQualitySetting = ValueNotifier<String>(
  Hive.box('settings').get('audioQuality', defaultValue: 'high'),
);

final showAudioQualityBadge = ValueNotifier<bool>(
  Hive.box('settings').get('showAudioQualityBadge', defaultValue: false),
);

final syncedLyricsEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('syncedLyricsEnabled', defaultValue: true),
);

final lyricsOffsetMs = ValueNotifier<int>(
  Hive.box('settings').get('lyricsOffsetMs', defaultValue: 0) as int,
);

/// The size of a sung lyric line, in logical pixels, matching Windows
/// `Settings.LyricsFontSize` (default 28, clamped 14–32).
final lyricsFontSize = ValueNotifier<double>(
  normalizeLyricsFontSize(
    Hive.box('settings')
        .get('lyricsFontSize', defaultValue: kDefaultLyricsFontSize),
  ),
);

void setLyricsFontSize(num? value) {
  final next = normalizeLyricsFontSize(value);
  if (lyricsFontSize.value != next) lyricsFontSize.value = next;
  if (Hive.isBoxOpen('settings')) {
    Hive.box('settings').put('lyricsFontSize', next).ignore();
  }
}

List<double> _readEqualizerGains() {
  final raw = Hive.box('settings')
      .get('equalizerBandGains', defaultValue: const <dynamic>[]);

  if (raw is List) {
    return raw.map((value) => value is num ? value.toDouble() : 0.0).toList();
  }

  return <double>[];
}

final equalizerEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('equalizerEnabled', defaultValue: false),
);

final equalizerBandGains = ValueNotifier<List<double>>(_readEqualizerGains());

Locale languageSetting = getLocaleFromLanguageCode(
  Hive.box('settings').get('languageCode', defaultValue: 'en') as String,
);

int themeModeSetting =
    Hive.box('settings').get('themeIndex', defaultValue: 0) as int;

String playlistSortSetting = Hive.box('settings')
    .get('playlistSortType', defaultValue: PlaylistSortType.default_.name);

String offlineSortSetting = Hive.box('settings')
    .get('offlineSortType', defaultValue: OfflineSortType.default_.name);

Color primaryColorSetting = Color(
  Hive.box('settings').get('accentColor', defaultValue: 0xFFFA2D48),
);

final appleMusicLyricsEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('appleMusicLyricsEnabled', defaultValue: true),
);

final liquidGlassQualitySetting = ValueNotifier<String>(
  Hive.box('settings').get('liquidGlassQuality', defaultValue: 'premium'),
);

/// Base presentation used by the player and lyrics surfaces.
///
/// `mornye` is the BitChord-style stage: lyric preview on the player, the
/// full-screen word-sweep lyrics mode and the glass transport stack.
/// `material` keeps the older plain stage for anyone who prefers it.
final appStyleSetting = ValueNotifier<String>(
  Hive.box('settings').get('appStyle', defaultValue: 'mornye'),
);

/// Persists the base app style. Unknown values fall back to `mornye`.
void setAppStyle(String style) {
  final normalized = style == 'material' ? 'material' : 'mornye';
  if (appStyleSetting.value == normalized) return;
  appStyleSetting.value = normalized;
  if (Hive.isBoxOpen('settings')) {
    Hive.box('settings').put('appStyle', normalized).ignore();
  }
}

/// Global glow strength for every liquid-glass surface.
///
/// `off` removes interaction glow entirely, `subtle` keeps a restrained
/// specular halo, and `dhruv` pushes blur, spread and opacity for the
/// signature glow. Buttons, icon buttons, menus and sheets all resolve
/// their glow from [getEffectiveGlassTheme], so one value drives the app.
final glowModeSetting = ValueNotifier<String>(
  Hive.box('settings').get('glowMode', defaultValue: 'subtle'),
);

/// Persists the glow mode and refreshes the shared glass theme.
void setGlowMode(String mode) {
  final normalized = switch (mode) {
    'off' => 'off',
    'dhruv' => 'dhruv',
    _ => 'subtle',
  };
  if (glowModeSetting.value == normalized) return;
  glowModeSetting.value = normalized;
  if (Hive.isBoxOpen('settings')) {
    Hive.box('settings').put('glowMode', normalized).ignore();
  }
  updateLiquidGlassTheme();
}

/// How Now Playing stages the artwork. Defaults to the original full-bleed
/// immersive look, so existing installs see no change after upgrading.
final playerStyleSetting = ValueNotifier<PlayerStyle>(
  PlayerStyle.fromStorage(Hive.box('settings').get('playerStyle')),
);

/// Persists and broadcasts a new Now Playing presentation.
void setPlayerStyle(PlayerStyle style) {
  if (playerStyleSetting.value == style) return;
  playerStyleSetting.value = style;
  if (Hive.isBoxOpen('settings')) {
    Hive.box('settings').put('playerStyle', style.storageValue).ignore();
  }
}

final liquidGlassBlurSetting = ValueNotifier<double>(
  (Hive.box('settings').get('liquidGlassBlur', defaultValue: 4.0) as num)
      .toDouble(),
);

final liquidGlassThicknessSetting = ValueNotifier<double>(
  (Hive.box('settings').get('liquidGlassThickness', defaultValue: 40.0) as num)
      .toDouble(),
);

final wordByWordLyricsEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('wordByWordLyricsEnabled', defaultValue: true),
);

final crossfadeDurationSetting = ValueNotifier<double>(
  (Hive.box('settings').get('crossfadeDuration', defaultValue: 0.0) as num)
      .toDouble(),
);

final gaplessPlaybackEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('gaplessPlaybackEnabled', defaultValue: true),
);

final autoResumePlaybackEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('autoResumePlaybackEnabled', defaultValue: false),
);

final pauseOnHeadphoneDisconnect = ValueNotifier<bool>(
  Hive.box('settings').get('pauseOnHeadphoneDisconnect', defaultValue: true),
);

/// Pause when the in-app volume slider reaches zero, and optionally resume
/// when it is raised again. Playback itself never depends on these.
final pauseOnVolumeZero = ValueNotifier<bool>(
  Hive.box('settings').get('pauseOnVolumeZero', defaultValue: true),
);

final resumeOnVolumeRaise = ValueNotifier<bool>(
  Hive.box('settings').get('resumeOnVolumeRaise', defaultValue: true),
);

/// Experimental D2 switch: try the signed-in YouTube Music session first when
/// resolving a stream. Off by default; the anonymous path is always the
/// fallback and is never modified.
final ytMusicSignedInPlayback = ValueNotifier<bool>(
  Hive.box('settings').get('ytMusicSignedInPlayback', defaultValue: false),
);

/// Last-resort stream resolution through the Cobalt bridge.
///
/// Every InnerTube client is tried first; this is only reached when all of
/// them refused the track. The request carries the public video id and no
/// account data, and the returned URL is short-lived.
final remoteStreamFallbackEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('remoteStreamFallbackEnabled', defaultValue: true),
);

void setRemoteStreamFallback(bool value) {
  remoteStreamFallbackEnabled.value = value;
  if (Hive.isBoxOpen('settings')) {
    Hive.box('settings').put('remoteStreamFallbackEnabled', value).ignore();
  }
}

/// BotGuard ("WebPO") tokens for YouTube's web clients.
///
/// Web clients mint URLs that stop authorising after the first megabyte
/// unless the request carries a PO token. The token is produced in a headless
/// WebView; turning this off falls back to the native and TV clients only.
final webPoTokensEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('webPoTokensEnabled', defaultValue: true),
);

void setWebPoTokensEnabled(bool value) {
  webPoTokensEnabled.value = value;
  if (Hive.isBoxOpen('settings')) {
    Hive.box('settings').put('webPoTokensEnabled', value).ignore();
  }
}

/// Besides YouTube, the fallback sources in `services/sources`.
///
/// Today that means a JioSaavn catalogue match, asked only when every YouTube
/// identity refused the track. Spotify is listed but cannot stream: its audio
/// is DRM-protected.
final crossSourceFallbackEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('crossSourceFallbackEnabled', defaultValue: true),
);

void setCrossSourceFallback(bool value) {
  crossSourceFallbackEnabled.value = value;
  if (Hive.isBoxOpen('settings')) {
    Hive.box('settings').put('crossSourceFallbackEnabled', value).ignore();
  }
}

/// The drifting colour mesh behind the player.
///
/// Kept for the legacy NowPlayingPage; the Mornye player reads
/// [playerBackgroundMode] instead.
final playerMeshBackgroundEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('playerMeshBackgroundEnabled', defaultValue: true),
);

void setPlayerMeshBackground(bool value) {
  playerMeshBackgroundEnabled.value = value;
  if (Hive.isBoxOpen('settings')) {
    Hive.box('settings').put('playerMeshBackgroundEnabled', value).ignore();
  }
}

/// What the full player renders behind its controls.
///
/// Existing installs are migrated from [playerMeshBackgroundEnabled]: mesh off
/// used to mean "blurred cover only", so those users land on
/// [PlayerBackgroundMode.blurredAlbumArt] instead of being reset to the
/// gradient.
final playerBackgroundMode = ValueNotifier<PlayerBackgroundMode>(
  _loadPlayerBackgroundMode(),
);

PlayerBackgroundMode _loadPlayerBackgroundMode() {
  final stored = Hive.box('settings').get('playerBackgroundMode');
  final parsed = PlayerBackgroundMode.fromStorage(stored);
  if (parsed != null) return parsed;
  return PlayerBackgroundMode.fromLegacyMesh(
    Hive.box('settings').get('playerMeshBackgroundEnabled'),
  );
}

void setPlayerBackgroundMode(PlayerBackgroundMode mode) {
  playerBackgroundMode.value = mode;
  if (Hive.isBoxOpen('settings')) {
    Hive.box('settings')
        .put('playerBackgroundMode', mode.storageValue)
        .ignore();
  }
}

final saveSearchHistoryEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('saveSearchHistoryEnabled', defaultValue: true),
);

final androidAutoEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('androidAutoEnabled', defaultValue: true),
);

final keepPlayingAfterDismiss = ValueNotifier<bool>(
  Hive.box('settings').get('keepPlayingAfterDismiss', defaultValue: true),
);

final searchQueueMode = ValueNotifier<String>(
  Hive.box('settings').get('searchQueueMode', defaultValue: 'search_results')
      as String,
);

void updateKeepPlayingAfterDismiss(bool value) {
  keepPlayingAfterDismiss.value = value;
  Hive.box('settings').put('keepPlayingAfterDismiss', value);
}

void updateSearchQueueMode(String value) {
  searchQueueMode.value = value;
  Hive.box('settings').put('searchQueueMode', value);
}

final streamingSourceSetting = ValueNotifier<String>(
  Hive.box('settings').get('streamingSource', defaultValue: 'YouTube Music'),
);

final cacheLimitMbSetting = ValueNotifier<double>(
  (Hive.box('settings').get('cacheLimitMb', defaultValue: 2048.0) as num)
      .toDouble(),
);

final smartCacheEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('smartCacheEnabled', defaultValue: true),
);

/// Animated cover art in the full player. Off by default on cellular so a
/// queue never spends a listener's data on clips they did not ask for.
final canvasEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('canvasEnabled', defaultValue: true),
);

final canvasWifiOnly = ValueNotifier<bool>(
  Hive.box('settings').get('canvasWifiOnly', defaultValue: true),
);

/// The full player's music-video surface. Canvas and video are independent:
/// turning one off leaves the other available.
final musicVideoEnabled = ValueNotifier<bool>(
  Hive.box('settings').get('musicVideoEnabled', defaultValue: true),
);

/// Epoch milliseconds of the first launch after install. Library's member
/// card needs a stable date; deriving it from the account would show the
/// cloud account's age rather than this device's listening history.
final firstSeenAt = ValueNotifier<int>(_readFirstSeenAt());

int _readFirstSeenAt() {
  final box = Hive.box('settings');
  final stored = box.get('firstSeenAt');
  if (stored is int && stored > 0) return stored;
  final now = DateTime.now().millisecondsSinceEpoch;
  box.put('firstSeenAt', now);
  return now;
}

GlassQuality parseGlassQuality(String q) {
  switch (q) {
    case 'premium':
      return GlassQuality.premium;
    case 'minimal':
      return GlassQuality.minimal;
    default:
      return GlassQuality.standard;
  }
}

/// Persists the explicit glass quality tier and refreshes the global theme.
///
/// The Glass Lab quality selector owns this value; the adaptive scope no
/// longer overrides it, so what the user picks is what every surface renders.
void setLiquidGlassQuality(String quality) {
  final normalized = switch (quality) {
    'standard' => 'standard',
    'minimal' => 'minimal',
    _ => 'premium',
  };
  if (liquidGlassQualitySetting.value == normalized) return;
  liquidGlassQualitySetting.value = normalized;
  if (Hive.isBoxOpen('settings')) {
    Hive.box('settings').put('liquidGlassQuality', normalized).ignore();
  }
  updateLiquidGlassTheme();
}

/// Resolves the shared glass theme from the Glass Lab config.
///
/// The tint colour is stored as `0xAARRGGBB`; its alpha is the separate
/// transparency value, so one colour works in both appearances.
GlassThemeData getEffectiveGlassTheme() {
  final config = glassConfigController.config;
  final tintColor = Color(config.tintColor).withValues(alpha: config.tint);
  final saturation = config.dynamicTint ? config.saturation : 1.0;
  final base = GlassThemeData.simple(
    blur: config.blur,
    thickness: config.thickness,
    quality: parseGlassQuality(liquidGlassQualitySetting.value),
    chromaticAberration: config.chromaticAberration,
    refractiveIndex: config.refraction,
    saturation: saturation,
  );

  // One glow palette for every glass surface. The raw tint stays readable
  // as the glow hue; only alpha, blur, spread and opacity change per mode.
  final glowHue = Color(config.tintColor);
  final glowColors = switch (glowModeSetting.value) {
    'off' => GlassGlowColors(
      primary: glowHue.withValues(alpha: 0),
      glowBlurRadius: 0,
      glowSpreadRadius: 0,
      glowOpacity: 0,
    ),
    'dhruv' => GlassGlowColors(
      primary: glowHue.withValues(alpha: 0.8),
      glowBlurRadius: 16,
      glowSpreadRadius: 0.2,
      glowOpacity: 1,
    ),
    _ => GlassGlowColors(
      primary: glowHue.withValues(alpha: 0.35),
      glowBlurRadius: 6,
      glowSpreadRadius: 0.05,
      glowOpacity: 0.8,
    ),
  };

  GlassThemeVariant tune(GlassThemeVariant variant) {
    final settings = variant.settings ?? const GlassThemeSettings();
    return variant.copyWith(
      glowColors: glowColors,
      settings: settings.copyWith(
        glassColor: tintColor,
        frost: config.frost,
        blur: config.blur,
        thickness: config.thickness,
        chromaticAberration: config.chromaticAberration,
        refractiveIndex: config.refraction,
        saturation: saturation,
      ),
    );
  }

  return GlassThemeData(
    style: base.style,
    light: tune(base.light),
    dark: tune(base.dark),
    interaction: base.interaction,
    brightness: base.brightness,
  );
}

/// Dock-specific glass settings, so the tab bar can be tuned independently
/// from the rest of the app while staying inside the same glass group.
LiquidGlassSettings getEffectiveDockGlassSettings({required bool isDark}) {
  final config = glassConfigController.config;
  final theme = liquidGlassThemeNotifier.value;
  final variant = isDark ? theme.dark : theme.light;
  final base = (variant.settings ?? const GlassThemeSettings()).applyTo(
    const LiquidGlassSettings(),
  );
  final color = Color(config.dockTintColor ?? config.tintColor);
  final alpha = config.dockTint ?? config.tint;
  return base.copyWith(
    blur: config.blur,
    frost: config.frost,
    thickness: config.thickness,
    chromaticAberration: config.chromaticAberration,
    refractiveIndex: config.refraction,
    saturation: config.dynamicTint ? config.saturation : 1.0,
    glassColor: color.withValues(alpha: alpha),
  );
}

final liquidGlassThemeNotifier = ValueNotifier<GlassThemeData>(
  getEffectiveGlassTheme(),
);

void updateLiquidGlassTheme() {
  liquidGlassThemeNotifier.value = getEffectiveGlassTheme();
}

final shuffleNotifier = ValueNotifier<bool>(
  Hive.box('settings').get('shuffleEnabled', defaultValue: false),
);

final repeatNotifier = ValueNotifier<AudioServiceRepeatMode>(
  AudioServiceRepeatMode.values[Hive.box('settings')
      .get('repeatMode', defaultValue: 0)],
);

// Non-storage notifiers

var sleepTimerNotifier = ValueNotifier<Duration?>(null);

// Server-Notifiers

final announcementURL = ValueNotifier<String?>(null);

void reloadSettingsFromStorage() {
  final settings = Hive.box('settings');

  shouldWeCheckUpdates.value = settings.get(
    'shouldWeCheckUpdates',
    defaultValue: null,
  );
  playNextSongAutomatically.value = settings.get(
    'playNextSongAutomatically',
    defaultValue: false,
  );
  useSystemColor.value = settings.get('useSystemColor', defaultValue: true);
  usePureBlackColor.value = settings.get(
    'usePureBlackColor',
    defaultValue: false,
  );
  offlineMode.value = settings.get('offlineMode', defaultValue: false);
  wrappedEnabled.value = settings.get('wrappedEnabled', defaultValue: true);
  sponsorBlockSupport.value = settings.get(
    'sponsorBlockSupport',
    defaultValue: false,
  );
  externalRecommendations.value = settings.get(
    'externalRecommendations',
    defaultValue: false,
  );
  useProxy.value = settings.get('useProxy', defaultValue: false);
  audioQualitySetting.value = settings.get(
    'audioQuality',
    defaultValue: 'high',
  );
  showAudioQualityBadge.value = settings.get(
    'showAudioQualityBadge',
    defaultValue: false,
  );
  ytMusicSignedInPlayback.value = settings.get(
    'ytMusicSignedInPlayback',
    defaultValue: false,
  );
  syncedLyricsEnabled.value = settings.get(
    'syncedLyricsEnabled',
    defaultValue: true,
  );
  lyricsFontSize.value = normalizeLyricsFontSize(
    settings.get('lyricsFontSize', defaultValue: kDefaultLyricsFontSize),
  );
  equalizerEnabled.value = settings.get(
    'equalizerEnabled',
    defaultValue: false,
  );
  equalizerBandGains.value = _readEqualizerGains();

  final restoredThemeIndex = settings.get('themeIndex', defaultValue: 0);
  if (restoredThemeIndex is int) themeModeSetting = restoredThemeIndex;

  final restoredLanguageCode = settings.get('languageCode', defaultValue: 'en');
  if (restoredLanguageCode is String) {
    languageSetting = getLocaleFromLanguageCode(restoredLanguageCode);
  }

  final restoredPlaylistSort = settings.get(
    'playlistSortType',
    defaultValue: PlaylistSortType.default_.name,
  );
  if (restoredPlaylistSort is String) {
    playlistSortSetting = restoredPlaylistSort;
  }

  final restoredOfflineSort = settings.get(
    'offlineSortType',
    defaultValue: OfflineSortType.default_.name,
  );
  if (restoredOfflineSort is String) {
    offlineSortSetting = restoredOfflineSort;
  }

  final restoredAccentColor = settings.get(
    'accentColor',
    defaultValue: 0xff91cef4,
  );
  if (restoredAccentColor is int) {
    primaryColorSetting = Color(restoredAccentColor);
  }

  shuffleNotifier.value = settings.get('shuffleEnabled', defaultValue: false);
  appleMusicLyricsEnabled.value = settings.get(
    'appleMusicLyricsEnabled',
    defaultValue: true,
  );
  liquidGlassQualitySetting.value = settings.get(
    'liquidGlassQuality',
    defaultValue: 'premium',
  );
  glowModeSetting.value = settings.get('glowMode', defaultValue: 'subtle');
  appStyleSetting.value = settings.get('appStyle', defaultValue: 'mornye');
  liquidGlassBlurSetting.value =
      (settings.get('liquidGlassBlur', defaultValue: 4.0) as num).toDouble();
  liquidGlassThicknessSetting.value = (settings.get(
    'liquidGlassThickness',
    defaultValue: 40.0,
  ) as num).toDouble();
  final restoredRepeatIndex = settings.get('repeatMode', defaultValue: 0);
  if (restoredRepeatIndex is int &&
      restoredRepeatIndex >= 0 &&
      restoredRepeatIndex < AudioServiceRepeatMode.values.length) {
    repeatNotifier.value = AudioServiceRepeatMode.values[restoredRepeatIndex];
  }
  glassConfigController.reloadFromStorage();
  updateLiquidGlassTheme();
}
