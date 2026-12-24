# Session State — Resume Card

> Read this first after compaction/session loss, then `docs/MASTER_PLAN.md`.
> Old root `PROGRESS.md` / `MASTERPLAN.md` are historical v1.4.0 and stale.

## Quick facts
- Repo: `C:\Rough\Antigravity\FluentMusic-Flutter` (Flutter/Android only; Windows repo is read-only reference).
- Branch: local `main`, HEAD = release `caf4adb` (`chore(release): FluentMusic v1.5.8`) + post-release docs commit; history on top of `0b4c9df` (quickfix follow-up + docs), `a3a69a3` (quickfix release), `83b608d` (Android-only workflow), `c48ee90`/`753076e` docs, `8c1edd0` (Phase 3: W2 + W9 + W11), `e726713` docs, `2434ccc` W5, `a228948` W10, `cc7b6b9` W8, `becca08` W7, `43ce21a` W6, `b5babc1` Phase 1; **main not pushed**.
- Tag `v1.5.8` pushed at `caf4adb`; feature branch `feat/phase1-parity` pushed through the post-release docs commit; **GitHub Release `v1.5.8` published** (run `51575299916`: Analyze ✓ Test ✓ Build ✓ Release ✓), APK asset `FluentMusic-universal-release.apk` (58,785,541 bytes, SHA-256 `0F03ECFAD9A86C0AB12AC86E6E3FC6997F0C19FFF2A3C586BD98810AD7B43E5F`), downloaded to `build/apk-artifact/FluentMusic-universal-release.apk`. CI workflow `Analyze (fast branch gate)` runs `flutter analyze` + full `flutter test` on ubuntu. W5 CI `51534844443` passed; Phase 3 CI `51561747662` (from `8c1edd0`) passed; quickfix APK run `51571392980` (from `0b4c9df`) passed.
- Remote `origin`: `FluentMusic-WinUI-Flutter`; remote `main` at `7600a3b`.
- `MainWindow.xaml` is pre-existing untracked user file — leave untouched.
- Local Flutter SDK: `C:\flutter\flutter\bin\flutter.bat` (3.47.9 / Dart 3.13.7; not on PATH).
- Local `flutter test` is blocked: native-asset hook `cnativeapi` needs MSVC (`No compiler configured on host 'windows_x64' with target 'windows_x64'`). CI on ubuntu is the full-suite gate; new test logic can be run in an isolated temp Flutter package.
- No Android SDK on this host (`ANDROID_HOME` unset), so APK/Kotlin compilation is validated by CI / static checks only.
- `dart analyze <files>` works (~3–4 min); `flutter analyze` without `--no-pub` can exceed 5 min locally.
- Pushing `main` triggers `build-apk.yml` release job (may overwrite existing `v1.5.8` assets) - **do not push without user confirmation**.
- **Platform direction (user decision):** Flutter repo builds **Android APK only**; the Flutter Windows desktop build has been removed from `build-apk.yml` (2026-12-24). Windows desktop releases come from the native WinUI repo (`C:\Rough\Antigravity\FluentMusic-Windows`, read-only reference) and must be shipped alongside the Android APK. Current in-flight build run `51562981946` (from `c48ee90`) was allowed to finish only to obtain its APK artifact.

## Current phase: v1.5.8 released (GitHub Release published; main still unpushed)

### Done
- [x] Merged `feat/ios27-redesign` into local `main` (`220aa79`) because user's screenshots match that UI.
- [x] Durable plan saved: `docs/MASTER_PLAN.md`, `docs/SESSION_STATE.md`; pointer in `GEMINI.md`.
- [x] **Phase 1** `b5babc1` + docs `61525d7`: `AppInfo` + dynamic version/About, update repo/filter/asset fixes (11 tests), press bounce, centered header pill + balanced progressive blur. CI `51392943619` passed.
- [x] CI fix `06f77a6`: install `libgtk-3-dev libx11-dev libxi-dev` in `.github/workflows/analyze-only.yml` so ubuntu builds `cnativeapi`.
- [x] **W6** `43ce21a`: WinUI Top Picks + Moods art copied to `assets/images/top_picks/` & `assets/images/moods/`; `featured_cards.dart`, `editorial_top_pick_card.dart`, interleaved `top_picks_section.dart`, `home_moods_section.dart` ("Find Your Mood"), Explore mood sheet/feed with real art, `home_page.dart` wiring.
- [x] **W7** `becca08`: `lib/services/lyrics/lrc_red_provider.dart` (Deezer search/track → ISRC → `lrc.red/s/{isrc}.ttml`/`.lrc`), `LyricsProvider.lrcRed` first in enum/default order with one-time migration for existing installs, `preferredLyricsProvider()`/`setPreferredLyricsProvider()`, manager case, `reloadLyrics()`, in-player "Lyrics source" submenu in `player_overflow_menu.dart` (moves provider to front + enables + persists + reloads), `test/lrc_red_provider_test.dart` (6 tests). CI `51394829670` passed.
- [x] **W8** `cc7b6b9`: 18-style Android home-screen icon changer.
  - `MainActivity.kt` now extends `AudioServiceActivity`, owns MethodChannel `com.fluentmusic.app/app_icon` (`getIconStyle`/`setIconStyle`), alias map synced with Dart; existing edge-to-edge/splash/refresh-rate code preserved.
  - `AndroidManifest.xml`: `MainActivity` (all existing deep-link/SEND/YouTube filters) + 18 `activity-alias` launcher entries; default alias `default-liquid` enabled; toggle via `PackageManager.setComponentEnabledSetting` (enable new first, then disable rest, `DONT_KILL_APP`).
  - Resources: 18 adaptive XMLs (`mipmap-anydpi-v26/ic_launcher_<res>.xml`), `values/app_icon_colors.xml` (sampled backgrounds), 180 PNGs (legacy + foreground across 5 densities); app icon/roundIcon now `@mipmap/ic_launcher_default_liquid`.
  - Dart: `lib/services/app_icon_service.dart`, `lib/screens/settings/app_icon_page.dart`, Android-only "APP ICON" section in `AppearanceSettingsPage`; preview assets `assets/images/app_icons/`.
  - `test/app_icon_service_test.dart` (13 tests): 13/13 passed in isolated temp package; `dart analyze` 0 errors/warnings on changed files.
  - CI `51398642920` passed.
- [x] **W10** `a228948`: calm UI + defaults.
  - `lib/services/lyrics/lyrics_font_size.dart` (`kDefaultLyricsFontSize = 28`, clamp 14–32, `lyricsFontSizeScale`); `lyricsFontSize` notifier + `setLyricsFontSize()` in `settings_manager.dart`; slider in `LyricsSettingsPage`; applied to Mornye player lyric renderers.
  - `musicVideoEnabled` now gates the Home music-video shelf/fetch and Search video tab/feed, reacting live to setting changes.
  - Reduced motion snaps glass springs/stretch instead of animating; calm copy/UI cleanup in glass lab, settings and now-playing.
  - `test/lyrics_font_size_test.dart`. CI `51404909919` passed.
- [x] **W5** `2434ccc`: song loading speed.
  - `lib/services/streaming/hedged_race.dart`: `runHedged` (hedge delay, immediate slot refill on null/error, `maxInFlight`, budget, `shouldStop`, per-attempt timeout, diagnostics callbacks) + 14 tests.
  - `lib/services/streaming/stream_url_cache_policy.dart`: `CachedStreamMetadata` JSON/legacy parsing, googlevideo `expire`-based validity (5 min margin, 10 min pot margin, 3 h cap, opaque 45 min, signed-in 1 h) + 21 tests.
  - `clients.dart`: ladder runs through `runHedged` (1.2 s hedge delay, unplayable fail-fast, probe 3 s, token budget 3 s); web rung attaches cached tokens synchronously and starts background `warmUp()` when the minter is cold.
  - `zen_stream_resolver.dart`: 3-client hedge (900 ms delay, 6 s budget, 4 s per attempt).
  - `common_services.dart`: Hive URL cache stores metadata (bytes/content-type/source/pot/signed-in) and validates from URL expiry without CDN probes; signed-in vs anonymous hedge (400 ms, 30 s budget); add-on vs Cobalt hedge (zero delay, 15 s budget); invalidation clears `${key}_date`.
  - `audio_service.dart`: preload concurrency 2→3, preload timeout 15 s, preload start 2 s→500 ms; records `resolutionMs`/`sourceBuildMs`; stops overwriting metadata cache with a bare URL.
  - `stream_diagnostics.dart` + page: stage timing (`resolve …ms · build …ms`) in rows; `stream_fallback.dart`: Cobalt timeout 15 s→8 s.
  - Verification: `dart format` clean, `flutter analyze` on all 12 touched files clean, 34/34 new tests pass in isolated temp package (root `flutter test` still MSVC-blocked locally). CI `51534844443` passed.
- [x] **Phase 3** `8c1edd0`: W2 hard 2-minute auto-update, W9 cross-device sync v2, W11 welcome/setup, README/release notes.
  - **W2**: `lib/services/updates/update_cadence.dart` pure constants (`kUpdateCheckInterval = 2 min`, 2 min cache TTL, 24 h prompt cooldown) + `shouldRunAutoUpdateCheck`; `main.dart` periodic timer started post-frame, paused on `paused`/`hidden`/`detached`, restarted on `resumed`, in-flight/offline/toggle/F-Droid guards; `update_service.dart` uses cadence constants and `value is! bool || value`; `updates_page.dart` copy says "Every 2 minutes while the app is open and online". `test/update_cadence_test.dart` (3 tests).
  - **W11**: `lib/services/onboarding/welcome_state.dart` (completion/version keys, existing-user keys, `shouldShowWelcome`/`hasExistingUserData`), `lib/screens/welcome_page.dart` (calm local-first setup: theme, glass quality, language, auto-update toggle, optional account link; persists completion; existing users never blocked), `router_service.dart` top-level `/welcome` route + redirect + `_needsWelcome()` persisting completion for existing installs. Audited startup writes: no allowlisted setting or library list is seeded before redirect (`glassConfig`/`glassConfigSchema`/`firstSeenAt` not allowlisted; `customPlaylists` write in `main.dart` only runs on manual playlist import). `test/welcome_state_test.dart` (4 tests).
  - **W9**: `lib/services/sync/sync_schema.dart` (snapshot v2, portable-settings allowlist `kPortableSettingKeys` excluding tokens/proxy/offline/welcome/icon state, LWW `mergePortableSettings`, Android/Windows song/play/history/playlist/preferences converters, `encodeBackupZip` matching Windows `AndroidBackup.cs` + `fluentmusic-sync.json`, `decodeBackupZip` with size caps/format/version validation + Windows/Android/legacy `koda-backup` v1 support); `SyncService` v2 snapshot with `settings` + `settingsUpdatedAt`, persisted `syncSettingsSeen`/`syncSettingsUpdatedAt` tracking, LWW apply + `reloadSettingsFromStorage()`, `.zip` export and `.zip`/`.json` import; `account_page.dart` copy/privacy note; `account_service.dart` doc; `build-apk.yml` + `build-arm64-apk.yml` forward optional `SUPABASE_URL` var / `SUPABASE_ANON_KEY` secret dart-defines (empty = local mode). `pubspec.yaml` adds `archive: ^4.7.1`; `test/sync_schema_test.dart` (11 tests).
  - **W12/W13**: README updated for welcome, sync v2 + zip backup + legacy JSON, 2-min update cadence, release Supabase vars/secrets, cross-device backup format. Pre-commit audit fixed a sync bug where `_keySettingsSeen` values were parsed as timestamps (would bump string/bool setting timestamps on every snapshot); now raw JSON values are compared. No additional confirmed screenshot/UX bugs identified this phase.
  - **Verification**: `dart format` clean; `flutter analyze` on all touched files has 0 errors/warnings (only pre-existing infos + `file_picker` `saveFile` deprecation infos); isolated temp package tests 52/52 pass (34 W5 + 3 W2 + 4 W11 + 11 W9); Phase 3 CI `51561747662` passed (Analyze ✓ Test ✓, run from `8c1edd0`).
- [x] **Quickfix release** `a3a69a3` (2026-12-24):
  - **Launcher icons zoomed-in**: all 18 adaptive foreground PNGs across mdpi–xxxhdpi had artwork filling 394/432px (~91%) while the Android adaptive safe zone is 66/108dp (~61%), so launchers cropped/zoomed them. Rescaled each foreground content bbox to 66dp safe-zone size (66/99/132/198/264px), centered on the transparent 108dp canvas with premultiplied-alpha LANCZOS; adaptive XMLs/background colors unchanged.
  - **Replay welcome screen**: About → Project card adds "Replay welcome screen" tile. `NavigationManager.replayWelcome()` sets `_welcomeReplay`, pushes `/welcome` (system back returns to About); router redirect bypasses existing-user auto-redirect only while replay is active and clears it when leaving; `WelcomePage._finish()` calls `endWelcomeReplay()` before going home.
  - **Top Picks real artwork**: `topPickArtworkUrl` now skips empty image fields and upgrades YouTube thumbnails with query strings preserved (`replaceFirstMapped`) and `hq720`; `topPickArtworkQuality` classifies the resolved/upgraded URL so `=w60`/`default.jpg` sources become high quality instead of low; `_TypographicCard` ("FOR YOU"/"BECAUSE YOU LIKE") now renders full-bleed real artwork with a dark scrim + play badge whenever a URL exists, keeping gradient/monogram only when no URL exists.
  - `test/top_pick_artwork_test.dart` (8 tests) added. `dart analyze` on all 5 changed Dart files + test: no issues.
  - Follow-up `0b4c9df`: path-aware thumbnail markers (`/default.jpg`, `/mqdefault.jpg`, `/hqdefault.jpg`, `/sddefault.jpg`) so `maxresdefault.jpg` is not misclassified low; first CI run `51570484411` failed only that new test.
  - **Verification**: APK run `51571392980` (from `0b4c9df`) passed Analyze/Test/Build.
- [x] **Release v1.5.8** `caf4adb` (2026-12-24): bump `pubspec.yaml` to `1.5.8+22`, fallback constants `lib/constants/version.dart` to `1.5.8`/`22`, README badge/heading to 1.5.8, CHANGELOG `1.5.8+22` entry; annotated tag `v1.5.8` pushed (`feat/phase1-parity` + tag). Run `51575299916` passed Analyze/Test/APK/Release; GitHub Release `v1.5.8` published non-draft/non-prerelease with `FluentMusic-universal-release.apk` (58,785,541 bytes, SHA-256 `0F03ECFAD9A86C0AB12AC86E6E3FC6997F0C19FFF2A3C586BD98810AD7B43E5F`), downloaded to `build/apk-artifact/FluentMusic-universal-release.apk`; release notes updated via `gh release edit v1.5.8`.

### In progress
- None (v1.5.8 published).

### Next
- Await user approval before pushing `main` / protecting release assets; W12/W13 remaining polish only if new verified bugs appear.
- Update this file + `docs/MASTER_PLAN.md` after every milestone; only push feature branch until user approves `main`.

## Key references
- Windows Top Picks art: `C:\Rough\Antigravity\FluentMusic-Windows\src\FluentMusic\Assets\Cards\TopPicks\`
- Windows Moods art: `...\Assets\Cards\Moods\`
- Card/mood mapping: `...\Helpers\FeaturedCards.cs`
- Lyrics reference: `...\FluentMusic.Core\Lyrics\LyricsClient.cs` (`lrc.red`)
- Icon styles: `...\Assets\Icons\` + `...\Helpers\AppIcons.cs`
- Windows settings reference: `...\FluentMusic.Core\Settings.cs` (`LyricsFontSize` default 28 clamp 14–32, `ShowsVideos` default true), `MainWindow.xaml.cs` `UpdateVideoSidebar`, `Pages\LyricsPanel.cs`, `Pages\SettingsPage.xaml(.cs)`
- Flutter update files: `lib/services/updates/update_service.dart`, `update_models.dart`, `lib/screens/settings/updates_page.dart`
- Header: `lib/widgets/chrome/fluent_page_header.dart`
- Press scaling: `lib/screens/bottom_navigation_page.dart`, `packages/liquid_glass_widgets/lib/widgets/interactive/glass_icon_button.dart`, `.../containers/glass_stepper.dart`, `.../containers/glass_swipe_actions.dart`
- Lyrics UI: `lib/mornye_player/widgets/player_lyrics.dart` (`_mornyeLyricFontSize = 34.0`), `lib/mornye_player/models/theme_settings.dart` (`lyricsTextScale`, `normalizeLyricsTextScale`), `lib/screens/settings/settings_subpages.dart` (`LyricsSettingsPage`)
- Video setting: `lib/services/settings_manager.dart` (`musicVideoEnabled`), `lib/screens/home_page.dart` (`_buildMusicVideosSection`), `lib/mornye_player/screens/mornye_player_screen.dart`
- App icons: `lib/services/app_icon_service.dart`, `lib/screens/settings/app_icon_page.dart`, `android/app/src/main/kotlin/com/fluentmusic/app/MainActivity.kt`, `android/app/src/main/AndroidManifest.xml`
- Lyrics size: `lib/services/lyrics/lyrics_font_size.dart`, `lib/services/settings_manager.dart` (`lyricsFontSize`, `setLyricsFontSize`), `lib/screens/settings/settings_subpages.dart`
- Streaming speed: `lib/services/streaming/hedged_race.dart`, `lib/services/streaming/stream_url_cache_policy.dart`, `lib/services/common_services.dart`, `lib/constants/clients.dart`, `lib/services/streaming/zen_stream_resolver.dart`, `lib/services/youtube/po_token_service.dart`, `lib/services/youtube/stream_diagnostics.dart`
- Updates cadence: `lib/services/updates/update_cadence.dart`, `lib/services/updates/update_service.dart`, `lib/main.dart` (`_startAutoUpdateChecks`/`_maybeCheckForUpdates`), `lib/screens/settings/updates_page.dart`, `test/update_cadence_test.dart`
- Welcome: `lib/services/onboarding/welcome_state.dart`, `lib/screens/welcome_page.dart`, `lib/services/router_service.dart` (`/welcome`, `_needsWelcome`, `replayWelcome`/`endWelcomeReplay`), `lib/screens/about_page.dart` (Replay tile), `test/welcome_state_test.dart`
- Top Picks art: `lib/widgets/top_picks/top_pick_artwork.dart`, `top_pick_card.dart`, `test/top_pick_artwork_test.dart`
- App icon foregrounds: `android/app/src/main/res/mipmap-*/ic_launcher_*_foreground.png` (safe-zone scaled 66/108dp)
- Sync v2/backup: `lib/services/sync/sync_schema.dart`, `lib/services/sync_service.dart`, `lib/screens/settings/account_page.dart`, `test/sync_schema_test.dart`; Windows reference `C:\Rough\Antigravity\FluentMusic-Windows\src\FluentMusic.Core\Library\AndroidBackup.cs`
- Release cloud keys: `lib/services/account_service.dart` (`CloudSyncConfig`), `.github/workflows/build-apk.yml`, `.github/workflows/build-arm64-apk.yml`

## Blockers
- None hard; local `flutter test`/APK build unavailable (CI covers both analyze and tests; Kotlin compile is not gated on this host).
- Pushing `main` blocked by `v1.5.8` release-overwrite risk until user confirms/protects.
- Clarify/mention to user: local `main` contains a merge commit (`220aa79`) from `feat/ios27-redesign` so the app matches their screenshots; remote is untouched.
