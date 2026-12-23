# Session State — Resume Card

> Read this first after compaction/session loss, then `docs/MASTER_PLAN.md`.
> Old root `PROGRESS.md` / `MASTERPLAN.md` are historical v1.4.0 and stale.

## Quick facts
- Repo: `C:\Rough\Antigravity\FluentMusic-Flutter` (Flutter/Android only; Windows repo is read-only reference).
- Branch: local `main`, HEAD `b5babc1` (Phase 1 on top of merge `220aa79` of `feat/ios27-redesign`; **main not pushed**).
- Remote `origin`: `FluentMusic-WinUI-Flutter`; remote `main` at `7600a3b`.
- `MainWindow.xaml` is pre-existing untracked user file — leave untouched.
- Local Flutter SDK: `C:\flutter\flutter\bin\flutter.bat` (3.47.9 / Dart 3.13.7; not on PATH).
- Verify: `& 'C:\flutter\flutter\bin\flutter.bat' analyze --no-fatal-infos --no-fatal-warnings` and `... test`.
- Pushing `main` triggers `build-apk.yml` release job (may overwrite existing `v1.5.7` assets) — **do not push without user confirmation**.

## Current phase: Phase 1 (in progress)

### Done
- [x] Merged `feat/ios27-redesign` into local `main` (`220aa79`) because user's screenshots match that UI.
- [x] `flutter pub get` after merge.
- [x] Durable plan saved: `docs/MASTER_PLAN.md`, `docs/SESSION_STATE.md`; pointer in `GEMINI.md`.

### Phase 1 work items
- [x] Create `lib/services/app_info.dart` (`package_info_plus` + `appVersion`/`appBuildNumber` fallback).
- [x] Update `lib/constants/version.dart` (`appVersion = '1.5.7'`, `appBuildNumber = '21'`, combined repo constants).
- [x] Load `AppInfo` before `runApp` in `lib/main.dart`.
- [x] Replace stale version/build strings: Settings, Updates (`+19`), About, router license page, desktop sidebar.
- [x] Settings About tile opens real `AboutPage`; About gets back button, dynamic version/build, combined repo/releases/licenses/credits.
- [x] Update service points at `FluentMusic-WinUI-Flutter`; filters prereleases/drafts/`win-*` tags for Android; `selectAsset` never returns non-APK Windows asset for Android.
- [x] Add `test/update_models_test.dart` (version compare, release eligibility, asset selection).
- [x] Press bounce: bottom dock `pressScale` 1.04; vendored `GlassIconButton` default 1.05; `GlassStepper` pressed grow; swipe action press grow.
- [x] Header pill centered on full width with symmetric guard for actions; progressive blur balanced (`maxSigma` 14 / `falloff` 1.2).
- [x] Announcement `check.json` URL + desktop sidebar version + repo links updated.

### Phase 1 verification
- [x] `flutter analyze --no-fatal-infos --no-fatal-warnings` green (exit 0; 0 errors / 0 warnings; 622 info lints, baseline ~626).
- [ ] `flutter test` full suite: blocked on this Windows host — `window_manager`/`objective_c` native-asset hooks need MSVC (`No compiler configured on host 'windows_x64' with target 'windows_x64'`). CI on ubuntu (analyze-only workflow) is the full-suite gate.
- [x] `test/update_models_test.dart` logic verified via an isolated temp Flutter package (11/11 tests passed) because root `flutter test` cannot build native hooks locally without MSVC.
- [x] Phase 1 committed locally: `b5babc1` (25 files; `MainWindow.xaml` left untracked). Feature-branch CI push pending.
- [ ] Update this file after CI result.

## Next workstreams (see `docs/MASTER_PLAN.md`)
- **Phase 2**: W5 song loading speed; W6 real WinUI Top Picks/Moods assets; W7 `lrc.red` + in-player provider changer; W8 Android icon changer (18 Windows styles); W10 calm UI polish/defaults.
- **Phase 3**: W2 hard 2-minute auto-update timer/copy; W9 cross-device settings/library sync; W11 welcome/setup screen; remaining W12/W13.

## Key references
- Windows Top Picks art: `C:\Rough\Antigravity\FluentMusic-Windows\src\FluentMusic\Assets\Cards\TopPicks\`
- Windows Moods art: `...\Assets\Cards\Moods\`
- Card/mood mapping: `...\Helpers\FeaturedCards.cs`
- Lyrics reference: `...\FluentMusic.Core\Lyrics\LyricsClient.cs` (`lrc.red`)
- Icon styles: `...\Assets\Icons\` + `C:\Rough\Antigravity\Fluentmusic icons\`
- Flutter update files: `lib/services/updates/update_service.dart`, `update_models.dart`, `lib/screens/settings/updates_page.dart`
- Header: `lib/widgets/chrome/fluent_page_header.dart`
- Press scaling: `lib/screens/bottom_navigation_page.dart`, `packages/liquid_glass_widgets/lib/widgets/interactive/glass_icon_button.dart`, `.../containers/glass_stepper.dart`, `.../containers/glass_swipe_actions.dart`
- Top Picks placeholders: `lib/widgets/top_picks/` + `lib/screens/home_page.dart`

## Blockers
- None currently.
- Clarify/mention to user: local `main` contains a merge commit (`220aa79`) from `feat/ios27-redesign` so the app matches their screenshots; remote is untouched. Push decision pending.
