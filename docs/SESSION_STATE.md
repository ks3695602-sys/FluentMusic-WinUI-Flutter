# Session State — Resume Card

> Read this first after compaction/session loss, then `docs/MASTER_PLAN.md`.
> Old root `PROGRESS.md` / `MASTERPLAN.md` are historical v1.4.0 and stale.

## Quick facts
- Repo: `C:\Rough\Antigravity\FluentMusic-Flutter` (Flutter/Android only; Windows repo is read-only reference).
- Branch: local `main`, HEAD `2434ccc` (W5) on top of `a228948` W10, `cc7b6b9` W8, `becca08` W7, `43ce21a` W6, `b5babc1` Phase 1; **main not pushed**.
- Feature branch `feat/phase1-parity` pushed at `2434ccc`; CI workflow `Analyze (fast branch gate)` runs `flutter analyze` + full `flutter test` on ubuntu. W10 CI `51404909919` passed; W5 CI `51534844443` started from `2434ccc` — verify.
- Remote `origin`: `FluentMusic-WinUI-Flutter`; remote `main` at `7600a3b`.
- `MainWindow.xaml` is pre-existing untracked user file — leave untouched.
- Local Flutter SDK: `C:\flutter\flutter\bin\flutter.bat` (3.47.9 / Dart 3.13.7; not on PATH).
- Local `flutter test` is blocked: native-asset hook `cnativeapi` needs MSVC (`No compiler configured on host 'windows_x64' with target 'windows_x64'`). CI on ubuntu is the full-suite gate; new test logic can be run in an isolated temp Flutter package.
- No Android SDK on this host (`ANDROID_HOME` unset), so APK/Kotlin compilation is validated by CI / static checks only.
- `dart analyze <files>` works (~3–4 min); `flutter analyze` without `--no-pub` can exceed 5 min locally.
- Pushing `main` triggers `build-apk.yml` release job (may overwrite existing `v1.5.7` assets) — **do not push without user confirmation**.

## Current phase: Phase 2 (in progress)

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
  - Verification: `dart format` clean, `flutter analyze` on all 12 touched files clean, 34/34 new tests pass in isolated temp package (root `flutter test` still MSVC-blocked locally). CI `51534844443` — verify.

### In progress
- [ ] Confirm W5 CI `51534844443` passed; fix if needed.

### Next
- Phase 3: W2 hard 2-minute auto-update timer/copy; W9 cross-device sync; W11 welcome/setup; remaining W12/W13.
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

## Blockers
- None hard; local `flutter test`/APK build unavailable (CI covers both analyze and tests; Kotlin compile is not gated on this host).
- Pushing `main` blocked by `v1.5.7` release-overwrite risk until user confirms/protects.
- Clarify/mention to user: local `main` contains a merge commit (`220aa79`) from `feat/ios27-redesign` so the app matches their screenshots; remote is untouched.
