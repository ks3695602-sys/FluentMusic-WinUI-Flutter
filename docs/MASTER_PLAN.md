# FluentMusic (Flutter / Android) — Master Plan

> Durable source of truth for the current Flutter-only workstream.
> Old root `MASTERPLAN.md` / `PROGRESS.md` are historical v1.4.0 notes — do not
> treat them as the active plan. Resume card lives in `docs/SESSION_STATE.md`.
>
> Last updated: 2026-12-24

## 1. Objective

Bring the Flutter Android app to **WinUI 0.5.0 parity** plus a calm, premium
Apple-like UI and the user-requested additions below.

Scope rules:
- Work **only** in `C:\Rough\Antigravity\FluentMusic-Flutter`.
- The Windows app at `C:\Rough\Antigravity\FluentMusic-Windows` is a
  **read-only reference** (assets, icon styles, `FeaturedCards.cs`,
  `LyricsClient.cs`, etc.). Never edit it from this workstream.
- Do not touch the pre-existing untracked `MainWindow.xaml` in this repo.
- Screenshots the user shared are the ground truth for UI. They match
  `feat/ios27-redesign` (shared glass header pill, new Library, bento Settings,
  editorial Top Picks), not the old `main` tree. `feat/ios27-redesign` was merged
  locally into `main` (`220aa79`) for that reason. Do not push until ready: pushing
  `main` triggers `.github/workflows/build-apk.yml` and its release job, which can
  overwrite an existing tag's release assets.

## 2. Ground truth / branch state

| Item | State |
|---|---|
| Working branch | `main` (local) |
| HEAD | `30184ed` release v1.5.10 (update-verification build: version bump for testing v1.5.9 → v1.5.10) + post-release docs commit, on top of `5637e61` (v1.5.9 docs), `23bd262` (v1.5.9 release), `cd55e84` (v1.5.8 docs), `caf4adb` (v1.5.8 release), `83b608d` Android-only workflow, `8c1edd0` Phase 3; tag `v1.5.10` at `30184ed`; `feat/phase1-parity` pushed; **main not pushed** |
| Remote | `origin` = `https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter.git` |
| Remote `main` | `7600a3b` (unmerged docs commit before this work) |
| Feature branch | `feat/phase1-parity` pushed through release `30184ed` + docs commit; release run `51645392279` passed and published `v1.5.10`; fast gate `51645371830` passed. CI workflow `Analyze (fast branch gate)` runs analyze + full `flutter test` on ubuntu |
| Flutter SDK | `C:\flutter\flutter\bin\flutter.bat` (Flutter 3.47.9 / Dart 3.13.7) |
| App version | `pubspec.yaml`: `1.5.10+24` |
| Combined releases | `v1.5.10` latest stable (Android APK from Flutter run `51645392279`: 58,892,621 bytes, SHA-256 `2E861DC39B350466FD67DF4790ACB74376839586013D78811A51164158DB9D11`; Windows releases come from WinUI repo separately); `v1.5.9` remains published; `win-v0.5.0` is a Windows prerelease |

### CI / verification log

| Run | Commit | Scope | Result |
|---|---|---|---|
| `51392943619` | `06f77a6` | Phase 1 + CI GTK/X11 deps | passed (analyze + full tests) |
| `51394829670` | `becca08` | W7 lrc.red + provider picker (incl. `test/lrc_red_provider_test.dart`) | passed |
| `51398642920` | `cc7b6b9` | W8 icon changer | passed |
| `51534844443` | `2434ccc` | W5 song loading speed | passed |
| `51561747662` | `8c1edd0` | Phase 3 (W2 + W9 + W11) | passed (analyze + full tests) |
| `51575299916` | `caf4adb` | v1.5.8 tag Build & Release | passed (Analyze ✓ Test ✓ Build ✓ Release ✓) |
| `51641167078` | `23bd262` | v1.5.9 fast branch gate | passed (Analyze + full tests) |
| `51641221541` | `23bd262` | v1.5.9 tag Build & Release | passed (Analyze ✓ Test ✓ Build ✓ Release ✓) |
| `51641221569` | `23bd262` | Liquid Glass Showcase release | passed (separate showcase release; v1.5.9 assets unchanged) |
| `51645371830` | `30184ed` | v1.5.10 fast branch gate | passed (Analyze + full tests) |
| `51645392279` | `30184ed` | v1.5.10 tag Build & Release | passed (Analyze ✓ Test ✓ Build ✓ Release ✓) |
| `51645392197` | `30184ed` | Liquid Glass Showcase release | passed (separate showcase release; v1.5.10 assets unchanged) |

## 3. User requirements (all must ship)

1. **WinUI parity UI** matching the screenshots: shared glass header, editorial
   Top Picks, bento Settings, Library/Search polish.
2. **Real WinUI Top Picks / Moods artwork** instead of gradient/letter
   placeholders.
3. **Fix slow song loading** (warm < 1.5 s, cold < 3 s targets).
4. **Android icon changer synced with Windows 18 icon styles**.
5. **Cross-device control/settings sync** (library + settings, Android ↔ Windows).
6. **Premium, calm, Apple-like UI** — no “vibecoded” look.
7. **Real About section** with dynamic version, links, licenses/credits.
8. **Hard 2-minute auto-update** checks (GitHub Releases), plus immediate
   open/resume checks and in-app Android APK download/install (v1.5.9).
9. **`lrc.red` lyrics provider**.
10. **Welcome / setup screen**.
11. **In-player lyrics provider changer**.
12. **Centered Home/header pill** and **balanced progressive blur**.
13. **Liquid-glass press must bounce/enlarge, never shrink**.
14. **Screenshot bug fixes** (only confirmed real bugs).
15. Persist the plan durably in the repo (this file + `SESSION_STATE.md`).

### Explicitly rejected as non-bugs (do NOT “fix”)

These came from earlier screenshot claims and were confirmed not to be bugs:
- Screenshots 1, 3, 4, 13, 14 claims.
- Bottom bar opacity.
- Mini-player placement.
- Settings UI / mini-player / bottom-bar designs.
- Home content header looking “cut” (the user had scrolled).

## 4. Workstreams

### W1 — App identity, dynamic version, About (Phase 1)
- Add `AppInfo` service using `package_info_plus`, with build-time fallback
  constants in `lib/constants/version.dart` (`appVersion`, `appBuildNumber`).
- Load `AppInfo` before `runApp` in `lib/main.dart`.
- Replace stale version strings (`1.5.4`, `+19`, `1.4.0`, “Liquid Glass 1.16”)
  in Settings, Updates, About, router license page, desktop sidebar.
- Replace the generic `showAboutDialog` with the real `AboutPage`; add a glass
  back button, dynamic version/build, combined repo link, releases link,
  licenses entry, and credits (Musify + liquid_glass_widgets).
- Update combined repo URLs to `FluentMusic-WinUI-Flutter`.

Acceptance: no hardcoded stale version/build numbers in UI; About opens from
Settings and routes; analyzer clean.

### W2 — Updates (Phase 1 + Phase 3) — DONE (`b5babc1` Phase 1, `8c1edd0` Phase 3)
Phase 1:
- Point update API/page URLs at `FluentMusic-WinUI-Flutter`.
- Fetch `/releases?per_page=20`, **ignore prereleases/drafts** and Windows-only
  `win-*` tags for Android.
- Fix `selectAsset` so Android never falls back to a Windows/non-APK asset
  (return `null` → release page URL when no APK exists).
- Use `AppInfo` for current version/build.
- Unit tests for version compare, prerelease eligibility, and asset selection.

Phase 3 (done `8c1edd0`):
- **Hard 2-minute auto-update**: pure cadence constants in
  `lib/services/updates/update_cadence.dart` (`kUpdateCheckInterval = 2 min`,
  2 min cache TTL, 24 h prompt cooldown, `shouldRunAutoUpdateCheck`); periodic
  timer in `lib/main.dart` starts post-frame, pauses on
  `paused`/`hidden`/`detached`, restarts on `resumed`, guards in-flight,
  offline, toggle and F-Droid; prompt cooldown honored; Updates page copy says
  "Every 2 minutes while the app is open and online"; `test/update_cadence_test.dart`
  (3 tests).
- **v1.5.9 (`23bd262`)**: switched checks to the public Releases Atom feed with
  ETag/304 (`update_feed.dart`), added immediate open/resume/online checks
  (`shouldRunOpenUpdateCheck`, 3 s open debounce), and shipped the in-app
  Android APK download/install flow: `update_download_service.dart` (`.part`
  Range resume, `Accept-Encoding: identity`, 3 retries, abortable cancel,
  size/SHA-256/`PK` validation, startup reconcile), `update_installer.dart`
  (FileProvider MethodChannel bridge, unknown-apps permission flow + pending
  install auto-resume), `update_install_flow.dart` (progress dialog +
  coordinator), `update_format.dart` (formatting helpers). Non-Android keeps
  the external browser fallback; F-Droid builds stay manual.

Acceptance: release list shows stable Android release, never a Windows
prerelease; update check works from the combined repo; tests cover selection.

### W3 — Liquid-glass press motion (Phase 1)
Root cause: app and vendored defaults shrink on press:
- `lib/screens/bottom_navigation_page.dart`: `pressScale: 0.96`.
- `packages/liquid_glass_widgets/lib/widgets/interactive/glass_icon_button.dart`:
  default `interactionScale = 0.95`.
- `glass_stepper.dart`: pressed scale `0.88`.
- `glass_swipe_actions.dart`: pressed action scale `0.92`.
Fix: press should **bounce/enlarge** (e.g. 1.04–1.06) with spring overshoot;
never shrink. `MornyeGlassPress` already swells and springs — keep as-is.

Acceptance: dock, header icon buttons, icon buttons app-wide, stepper and swipe
actions grow on press; no shrink transforms introduced.

### W4 — Header pill centering + balanced progressive blur (Phase 1)
Root cause: `FluentPageHeaderDelegate` positioned the collapsed pill with
`left: horizontalInset, right: trailingInset`, shifting its center left by half
the action width.
Fix: position the pill full-width (`left: 0, right: 0`), center it, and apply
symmetric horizontal padding/max-width so it truly centers on screen while
never overlapping trailing actions.
Blur balance: header `ProgressiveBlur` currently uses default `maxSigma: 18`
with `falloff: 1.1` (spreads heavy blur too deep). Reduce to a lighter balanced
value (e.g. `maxSigma: 14`, `falloff: 1.2`) and keep scrim subtle; verify over
artwork in dark/light.

Acceptance: pill centered on all top-level tabs; actions still tappable; blur
frosts status bar without muddying content.

### W5 — Song loading speed (Phase 2) — DONE `2434ccc`
Current slow chain: sequential URL cache (3 h) → `ytMusicPlaybackService`
`tryResolveStreamUrl` → `ZenStreamResolver` (3 clients × 4 s, 8 s budget) →
13-client ladder × 5 s with 1 MB boundary probe + PO token (8 s mint / 45 s
init / 9 s budget, 5 min failure TTL / headless WebView) → `SourceRegistry` →
Cobalt 15 s; preload concurrency 2.
Targets: **warm < 1.5 s, cold < 3 s**.
Implementation:
- `lib/services/streaming/hedged_race.dart`: `runHedged` starts the next
  attempt after `hedgeDelay`, refills a freed slot immediately on `null`/error,
  enforces `maxInFlight`, a whole-race budget, `shouldStop`, per-attempt
  timeout and diagnostics callbacks. 14 tests.
- `lib/services/streaming/stream_url_cache_policy.dart`:
  `CachedStreamMetadata` (url, totalBytes, contentType, source, poTokenBound,
  signedIn) with JSON/legacy parsing; validity from the googlevideo `expire`
  parameter (5 min margin, 10 min for PO-token URLs, 3 h cap) instead of CDN
  probes; opaque URLs 45 min, signed-in 1 h. 21 tests.
- Ladder (`clients.dart`) runs rungs through `runHedged` (1.2 s hedge delay,
  unplayable fail-fast, probe timeout 3 s, token budget 3 s); web rungs attach
  cached tokens synchronously and start background `warmUp()` when the BotGuard
  minter is cold instead of blocking on WebView start-up.
- Zen fast path hedges its 3 identities (900 ms delay, 6 s budget, 4 s per
  attempt); signed-in vs anonymous resolution hedges (400 ms, 30 s budget);
  add-on source vs Cobalt fallback hedges (zero delay, 15 s budget).
- URL cache stores metadata and skips the pre-play probe; invalidation clears
  `${key}_date`; `audio_service.dart` stops rewriting a bare URL over it.
- Preload concurrency 2→3, preload timeout 15 s, preload start delay 2 s→500 ms;
  Cobalt timeout 15 s→8 s; diagnostics record `resolutionMs`/`sourceBuildMs` and
  show them in the stream diagnostics page.
- Verified: `flutter analyze` clean on touched files, 34/34 new tests pass in
  isolated temp package; CI `51534844443` — verify.

### W6 — Real Top Picks / Moods assets (Phase 2) — DONE `43ce21a`
Replace gradient/letter monogram placeholders in `lib/widgets/top_picks/` with
real WinUI art from:
- `C:\Rough\Antigravity\FluentMusic-Windows\src\FluentMusic\Assets\Cards\TopPicks\`
  (`replay-26.jpg`, `new-music.jpg`, `heavy-rotation.jpg`,
  `discovery-station.jpg`, `your-station.jpg`, `energy-mix.jpg`,
  `pritam-station.jpg`)
- `...\Assets\Cards\Moods\` (`energy.png`, `relax.png`, `feeling-blue.png`,
  `feel-good.png`, `focus.png`, `heartbreak.png`, `on-repeat.png`)
- Reference mapping: `Helpers\FeaturedCards.cs`.
Implementation: assets copied to `assets/images/top_picks/` and
`assets/images/moods/` (declared in `pubspec.yaml`); `featured_cards.dart`
holds the WinUI mapping; `editorial_top_pick_card.dart` renders real art with
graceful fallback; `top_picks_section.dart` interleaves WinUI editorial cards
with picked songs; `home_moods_section.dart` adds the Home "Find Your Mood"
shelf; Explore uses the real mood art and taps open
`showExploreMoodSheet` (`home_page.dart` wiring).

### W7 — Lyrics: `lrc.red` + in-player provider changer (Phase 2) — DONE `becca08`
- Add provider `lrc_red` modeled on Windows
  `FluentMusic.Core\Lyrics\LyricsClient.cs`: Deezer search/track → ISRC →
  `https://lrc.red/s/{isrc}.ttml` then `.lrc`.
  - Implemented in `lib/services/lyrics/lrc_red_provider.dart`; Deezer
    `api.deezer.com/search` → `/track/{id}` → ISRC.
- Default order: `[lrc_red, youlyplus, betterlyrics, lrclib]` — `lrc.red` is
  first in the enum/default order; existing installs are migrated once by
  inserting it at the front. Provider fetching intentionally stays sequential
  (no parallel/rank refactor) so existing sync/ordering behaviour is preserved.
- In-player provider changer: "Lyrics source" submenu in the player overflow
  menu (`player_overflow_menu.dart`) moves the chosen provider to the front,
  enables it, persists the preference via `setPreferredLyricsProvider()`, and
  calls `metadata.reloadLyrics()` to refresh in place.
- Word-sync/time-offset features unchanged; `test/lrc_red_provider_test.dart`
  adds 6 tests.

### W8 — Android icon changer + 18 styles (Phase 2) — DONE `cc7b6b9`
Mirror the 18 Windows icon style IDs:
`clear-glass`, `dark-graphite`, `dark-round`, `default-dark`, `default-flat`,
`default-liquid`, `liquid-glass-dark`, `liquid-glass-orb`, `monochrome`,
`neon-amber`, `neon-cyan`, `neon-green`, `neon-purple`, `neon-red`,
`tinted-amber`, `tinted-blue`, `tinted-green`, `tinted-purple`.
Source art: `FluentMusic-Windows\src\FluentMusic\Assets\Icons\` (read-only).
Implementation:
- `MainActivity` extends `AudioServiceActivity` and registers MethodChannel
  `com.fluentmusic.app/app_icon` (`getIconStyle` / `setIconStyle`).
- Manifest declares `MainActivity` plus 18 `activity-alias` launcher entries
  (`com.fluentmusic.app.icons.Icon<Camel>`); default alias `default-liquid`
  enabled, all others disabled. Switching enables the new alias first, then
  disables the rest with `DONT_KILL_APP` so playback survives.
- 18 adaptive icon XMLs (`mipmap-anydpi-v26/ic_launcher_<res>.xml`), 18
  sampled backgrounds in `res/values/app_icon_colors.xml`, and 180 PNGs
  (legacy 48/72/96/144/192 + foreground 108/162/216/324/432 in
  mdpi..xxxhdpi). App icon/roundIcon default to `ic_launcher_default_liquid`.
- Dart: `lib/services/app_icon_service.dart` (catalogue, channel wrapper,
  Hive `settings.appIconStyle` persistence, platform sync);
  `lib/screens/settings/app_icon_page.dart` (preview card + 3-col picker
  grid); Android-only "APP ICON" section in `AppearanceSettingsPage`.
- Preview PNGs bundled in `assets/images/app_icons/`.
- Caveat: some launchers/surfaces (splash, notifications, recents) keep the
  static application icon (`default-liquid`) or refresh after a moment.
- `test/app_icon_service_test.dart` (13 tests) checks catalogue ↔ manifest ↔
  Kotlin map ↔ resources and channel/persistence behaviour; passed in isolated
  package locally, full suite gated by CI.

### W9 — Cross-device sync (Phase 3) — DONE `8c1edd0`
Implemented:
- `lib/services/sync/sync_schema.dart`: snapshot v2 with library lists +
  portable settings (`kPortableSettingKeys` allowlist excludes account tokens,
  proxy, offline mode, icon style, welcome state); last-write-wins settings
  merge (`mergePortableSettings`) with normalization helpers; converters for
  Android/Windows song, play history, custom-playlist and saved-playlist shapes;
  `encodeBackupZip` writes `manifest.json` (`format: fluentmusic-backup`,
  `formatVersion: 2`), `profiles.json`, `profile-data.json`,
  `files/playlists/<id>.json`, `preferences.json` and a full-fidelity
  `fluentmusic-sync.json`; `decodeBackupZip` validates format/version with size
  caps and reads Flutter, Android/Windows and legacy `koda-backup` v1 archives.
- `lib/services/sync_service.dart`: v2 snapshots, settings collection with
  persisted `syncSettingsSeen`/`syncSettingsUpdatedAt` timestamps (raw JSON
  seen-value comparison), LWW apply + `reloadSettingsFromStorage()`, `.zip`
  export, `.zip`/`.json` import with friendly `SyncBackupException` messages;
  cloud sync remains merge-only (union by id, local wins, no deletion
  propagation) and `test/sync_schema_test.dart` adds 11 tests.
- `lib/screens/settings/account_page.dart` update UI/copy ("Export library
  backup"/"Import library backup", privacy note); account remains optional and
  guest/local mode works 100%.
- Release config: `CloudSyncConfig` keys stay `String.fromEnvironment`;
  `.github/workflows/build-apk.yml` (APK only; Flutter Windows build removed —
  native WinUI repo owns Windows desktop releases) and
  `.github/workflows/build-arm64-apk.yml` forward optional
  `--dart-define=SUPABASE_URL=${{ vars.SUPABASE_URL }}` and
  `--dart-define=SUPABASE_ANON_KEY=${{ secrets.SUPABASE_ANON_KEY }}` (empty =
  local mode; no keys in repo). `pubspec.yaml` adds `archive: ^4.7.1`.

### W10 — Premium calm UI pass (Phase 2) — DONE `a228948`
- Audit surfaces, spacing, typography, color, motion; remove leftover “vibecoded”
  gradients/cyan/purple or jokey copy; keep glass only on chrome.
- Align defaults with plan: `ShowsVideos = true`; lyrics font size 28 with clamp
  14–32.
  - Implemented: `lib/services/lyrics/lyrics_font_size.dart` (default 28, clamp
    14–32, `lyricsFontSizeScale`), `lyricsFontSize` notifier +
    `setLyricsFontSize()` in `settings_manager.dart`, slider in
    `LyricsSettingsPage`, applied to Mornye player lyric renderers;
    `test/lyrics_font_size_test.dart`.
  - `musicVideoEnabled` gates the Home music-video shelf/fetch and Search video
    tab/feed and reacts live to setting changes.
- Polish Settings bento, Home shelves, Library, Search, player menu transitions.
- Respect reduced-motion (glass springs/stretch snap when reduce-motion is on);
  keep press bounce subtle for calm feel; calm copy pass.
- CI `51404909919` passed.

### W11 — Welcome / setup screen (Phase 3) — DONE `8c1edd0`
First-run onboarding: calm welcome, optional account sign-in/skip (local-first),
language/region, theme/glass quality, notification/update preferences, then enter
Home. Persist completion flag; never block existing users.
- `lib/services/onboarding/welcome_state.dart`: completion/version keys,
  existing-user setting keys, `shouldShowWelcome`, `hasExistingUserData`.
- `lib/screens/welcome_page.dart`: calm local-first setup for theme, liquid
  glass quality, language, automatic 2-minute update checks and optional account
  link; persists settings + completion and enters Home.
- `lib/services/router_service.dart`: top-level `/welcome` route, redirect
  guard; existing installs (any allowlisted/known setting key or non-empty
  library list) are marked complete instead of being blocked. Startup audit
  confirmed fresh installs do not seed any detection key/list before redirect.
- `test/welcome_state_test.dart` (4 tests).

### W12 — Confirmed screenshot / UX bug fixes
Only real bugs found in verification; do not re-litigate rejected items above.
Track each real bug in `SESSION_STATE.md` with repro + fix commit.
- Phase 3 verification: fixed sync settings "seen" parsing (string/bool settings
  were being parsed as timestamps and bumped on every snapshot) inside `8c1edd0`;
  fixed W2 update auto-check toggle bool handling. No other confirmed screenshot
  or UX bugs identified this phase.

### W13 — Release, CI, docs
- Gate every phase with `flutter analyze --no-fatal-infos --no-fatal-warnings`
  and `flutter test` using the local SDK.
- Do not push `main` until release assets are protected/ready (push triggers
  `build-apk.yml` release job and may overwrite `v1.5.8` assets).
- Keep README/docs screenshots consistent with the merged redesign.
- Update user-facing docs for new features (About, updates cadence, lrc.red,
  icon styles, sync, welcome).
- Phase 3 done `8c1edd0`: README updated for first-run welcome, library +
  portable-settings sync, Windows-compatible zip backup + legacy `.json` import,
  hard 2-minute update checks and release workflow Supabase vars/secrets;
  release workflows forward optional Supabase dart-defines (empty = local mode).
- Platform direction: Flutter repo workflow builds Android APK only; the
  `build-windows` job (Flutter Windows desktop) was removed and the release
  body no longer publishes `FluentMusic-windows-x64.zip`. Windows desktop
  releases are produced from the native WinUI repo and must be released
  alongside the Android APK.
- Quickfix `a3a69a3`: launcher adaptive foreground PNGs rescaled from ~91% to
  the 66/108dp safe zone (all 18 styles × 5 densities) to stop launcher zoom;
  About adds a "Replay welcome screen" tile with router replay override;
  Top Picks upgrades YouTube/Google cover URLs (query-safe), classifies quality
  after upgrade, and the "FOR YOU"/"BECAUSE YOU LIKE" typographic card now uses
  full-bleed real song artwork with a dark scrim. `test/top_pick_artwork_test.dart`
  added (8 tests; follow-up `0b4c9df` fixed path-aware thumbnail markers).
  APK run `51571392980` passed; release tag `v1.5.8` at `caf4adb`
  published via run `51575299916`; release APK SHA-256
  `0F03ECFAD9A86C0AB12AC86E6E3FC6997F0C19FFF2A3C586BD98810AD7B43E5F`.
- Release `v1.5.9` `23bd262`: Atom-feed update checks with ETag/304, immediate
  open/resume/online checks, in-app Android APK download + installer hand-off,
  FileProvider config (`AndroidManifest.xml`, `res/xml/file_paths.xml`,
  `MainActivity.kt` `app_update` channel), tests (`update_feed_test.dart`,
  `update_format_test.dart`, extended cadence/model tests), version/docs bump to
  `1.5.9+23`; tag `v1.5.9` published via run `51641221541` (non-draft /
  non-prerelease, APK 58,892,625 bytes, SHA-256
  `F3BE9E58656F44B201787700990D6B7F59AC49E23F405AEB90026EB99325AB40`); old
  v1.5.8 builds still discover v1.5.9 via the legacy REST check.
- Release `v1.5.10` `30184ed`: version-bump update-verification build
  (`1.5.10+24`, README/CHANGELOG sync) so the user can test v1.5.9 → v1.5.10
  end to end (Atom feed discovery, in-app download, validation, in-place
  install). Tag `v1.5.10` published via run `51645392279` (non-draft /
  non-prerelease, APK 58,892,621 bytes, SHA-256
  `2E861DC39B350466FD67DF4790ACB74376839586013D78811A51164158DB9D11`, same
  committed signing keystore as v1.5.9); release notes updated to explain the
  test flow; Atom feed verified with `v1.5.10` first; asset URL verified
  `302 → 200` with `Content-Length: 58892621`.

## 5. Phases

| Phase | Scope | Status |
|---|---|---|
| **Phase 1** | Docs/plan, W1 dynamic version + About, W2 update repo/filter/asset fixes, W3 press bounce, W4 header centering + blur balance | Done (`b5babc1`, CI passed) |
| **Phase 2** | W5 loading speed, W6 real Top Picks/Moods art, W7 lrc.red + provider changer, W8 icon changer, W10 calm UI polish | Done — W5 `2434ccc`, W6 `43ce21a`, W7 `becca08`, W8 `cc7b6b9`, W10 `a228948`; W5 CI `51534844443` passed |
| **Phase 3** | W2 hard 2-min auto-update, W9 cross-device sync, W11 welcome/setup, README/release polish | Done `8c1edd0`; 52/52 isolated tests; CI `51561747662` passed; Android-only release workflow (WinUI owns Windows) |
| **v1.5.9** | Reliable Atom-feed checks + open/resume checks, in-app APK download/install | Done `23bd262`; CI `51641167078` / `51641221541` passed; release published |
| **v1.5.10** | Update-verification build (version bump for testing v1.5.9 → v1.5.10) | Done `30184ed`; CI `51645371830` / `51645392279` passed; release published; awaiting user test |

## 6. Acceptance criteria (global)

- UI matches the user's screenshots (shared glass header, editorial Home,
  Library, bento Settings, player menu) without regressing existing playback,
  lyrics sync, offline mode, Android Auto, or desktop Flutter support.
- Liquid-glass controls enlarge/spring on press; no default shrink presses.
- Header pill is optically centered; progressive blur is balanced and readable
  in dark/light.
- Top Picks/Moods use real WinUI art.
- Song load meets warm < 1.5 s / cold < 3 s targets in diagnostics.
- Update service reads stable Android release from combined repo, never picks
  Windows prerelease/assets, and checks on the 2-minute cadence in Phase 3.
- `lrc.red` present and in-player provider change works.
- Android icon changer includes all 18 Windows style IDs.
- About shows live version/build from `package_info_plus` and working links.
- Cross-device sync is optional and never blocks guest/local usage.
- `flutter analyze --no-fatal-infos --no-fatal-warnings` and `flutter test` pass
  before each milestone.

## 7. Risks / guardrails

- **Release overwrite risk**: pushing `main` triggers `build-apk.yml` which may
  update an existing release tag derived from pubspec (`1.5.10`). Confirm with user
  before pushing or bump version/protect release first.
- **Vendored package edits**: `packages/liquid_glass_widgets` is in-repo; keep
  patches minimal and documented; never guess `Glass*` APIs without checking
  source or `docs/GLASS_API.md`.
- **Windows reference only**: copy assets/patterns from Windows repo, never edit
  it; never touch untracked `MainWindow.xaml`.
- **Test isolation**: use isolated profiles (`usesRoot:false`) and only `fm-*`
  test processes; never kill user processes.
- **Local SDK**: `flutter` is not on PATH; use `C:\flutter\flutter\bin\flutter.bat`.
- **No network assumptions**: updates/lyrics/streams need offline-safe fallbacks.
