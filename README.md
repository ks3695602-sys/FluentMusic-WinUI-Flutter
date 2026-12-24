<div align="center">

<p>
  <img src="docs/images/fluentmusic-icon.png" width="96" alt="FluentMusic for Android icon" />
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/images/windows/icon.png" width="96" alt="FluentMusic for Windows icon" />
</p>

# FluentMusic

### WinUI + Flutter · Your music, on repeat.

**A fast, liquid-glass YouTube Music player — native on Windows 11 with WinUI 3, and on Android with Flutter.**

[![Windows 0.5.0](https://img.shields.io/badge/Windows-0.5.0-0078D4?style=for-the-badge&logo=windows&logoColor=white)](https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/tag/win-v0.5.0)
[![Android 1.5.10](https://img.shields.io/badge/Android-1.5.10-3DDC84?style=for-the-badge&logo=android&logoColor=white)](https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/latest)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.9-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
[![.NET](https://img.shields.io/badge/.NET-10-512BD4?style=for-the-badge&logo=dotnet&logoColor=white)](https://dotnet.microsoft.com)
[![License](https://img.shields.io/github/license/ks3695602-sys/FluentMusic-WinUI-Flutter?style=for-the-badge&labelColor=0d1117&color=FA2D48)](LICENSE)

[**Windows**](#-fluentmusic-for-windows) · [**Android**](#-fluentmusic-for-android) · [**Download**](#download) · [**Build**](#build-from-source) · [**Credits**](#credits) · [**License**](#license)

</div>

> [!IMPORTANT]
> FluentMusic is an independent, community-built, open-source client. It is **not affiliated with, endorsed by, or connected to YouTube, Google, Last.fm, Discord, or any other music service.**

---

## Two apps, one music player

<table>
<tr>
<td width="50%" valign="top" align="center">
  <img src="docs/images/windows/icon.png" width="84" alt="FluentMusic for Windows" />
  <h3>FluentMusic for Windows</h3>
  <p><b>Native WinUI 3 · .NET 10 · Windows 11</b></p>
  <p>Mica and Acrylic surfaces, a floating liquid-glass player bar, word-by-word lyrics, a full queue, downloads, Last.fm scrobbling, Discord presence and a mini player — built into the Windows shell.</p>
  <p><a href="#-fluentmusic-for-windows"><b>Explore Windows →</b></a></p>
</td>
<td width="50%" valign="top" align="center">
  <img src="docs/images/fluentmusic-icon.png" width="84" alt="FluentMusic for Android" />
  <h3>FluentMusic for Android</h3>
  <p><b>Flutter 3.47 · Real shader liquid glass · Android 7.0+</b></p>
  <p>Shader-based liquid glass, Mornye and Material styles, glowing word-synced lyrics, offline downloads, an equalizer, Android Auto and optional YouTube Music sync.</p>
  <p><a href="#-fluentmusic-for-android"><b>Explore Android →</b></a></p>
</td>
</tr>
</table>

<p align="center">
  <img src="docs/images/windows/home.png" width="64%" alt="FluentMusic for Windows home screen" />
  &nbsp;
  <img src="docs/images/android/player-blinding-lights.jpg" width="15%" alt="FluentMusic for Android player" />
</p>
<p align="center"><sub><b>Windows 11 (WinUI 3)</b> and <b>Android (Flutter)</b> — the same library, lyrics and liquid glass in two native homes.</sub></p>

---

## Download

### Windows 11 (x64)

<table>
<tr>
<td width="34%" valign="top">
  <img src="docs/images/windows/icon.png" width="56" alt="FluentMusic for Windows" />
  <h4>FluentMusic for Windows 0.5.0</h4>
  <p><b>setup.exe</b> — recommended. One file to download; double-click to install per-user with a Start menu entry. No administrator rights.</p>
  <p><a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/download/win-v0.5.0/FluentMusic-0.5.0.0-win-x64-setup.exe"><b>Download setup.exe</b></a></p>
</td>
<td width="33%" valign="top">
  <h4>Other installers</h4>
  <ul>
    <li><a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/download/win-v0.5.0/FluentMusic-0.5.0.0-win-x64.msi"><b>MSI installer</b></a> — per-user Windows Installer package.</li>
    <li><a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/download/win-v0.5.0/FluentMusic-0.5.0.0-win-x64-portable.zip"><b>Portable ZIP</b></a> — unzip anywhere and run <code>FluentMusic.exe</code>; nothing is installed or registered.</li>
    <li><a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/tag/win-v0.5.0">Release notes — win-v0.5.0</a></li>
  </ul>
</td>
<td width="33%" valign="top">
  <h4>Good to know</h4>
  <ul>
    <li>Windows 11 22H2 or newer, x64. The app is self-contained — no separate .NET install needed.</li>
    <li>The builds are unsigned, so SmartScreen may warn. Choose <b>More info → Run anyway</b>.</li>
    <li>Installing over an older copy keeps your library and settings.</li>
  </ul>
</td>
</tr>
</table>

### Android 7.0+

<table>
<tr>
<td width="34%" valign="top">
  <img src="docs/images/fluentmusic-icon.png" width="56" alt="FluentMusic for Android" />
  <h4>FluentMusic for Android 1.5.10</h4>
  <p><b>Universal APK</b> — one build for ARM and ARM64 phones. No account required.</p>
  <p><a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/latest/download/FluentMusic-universal-release.apk"><b>Download APK</b></a></p>
</td>
<td width="33%" valign="top">
  <h4>Releases</h4>
  <ul>
    <li><a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases">All releases</a> — notes, older versions and every asset.</li>
    <li>Windows desktop releases come from the native WinUI app above, not this Flutter codebase.</li>
  </ul>
</td>
<td width="33%" valign="top">
  <h4>Install the APK</h4>
  <ol>
    <li>Download <code>FluentMusic-universal-release.apk</code>.</li>
    <li>Open it on your phone.</li>
    <li>If prompted, allow your browser or file manager to <b>install unknown apps</b>.</li>
    <li>Install and open FluentMusic.</li>
    <li>Later updates download and install right inside the app from <b>Settings → Updates</b>.</li>
  </ol>
</td>
</tr>
</table>

---

## FluentMusic for Windows

**Native WinUI 3 on Windows 11 — Mica, Acrylic and real optical liquid glass on the floating player.**

FluentMusic for Windows is the Windows member of the FluentMusic family, built with Windows' own design system: WinUI 3, .NET 10, Mica/Acrylic and the Windows shell's own surfaces. Its source lives on the [`winui` branch](https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/tree/winui); the `main` branch holds the Flutter app.

<table>
<tr>
<td width="50%">
  <img src="docs/images/windows/home.png" alt="FluentMusic for Windows home" />
  <br/><sub><b>Home</b> — Play Again, quick picks, recently played and your top artists.</sub>
</td>
<td width="50%">
  <img src="docs/images/windows/lyrics.png" alt="FluentMusic for Windows Now Playing and lyrics" />
  <br/><sub><b>Now Playing &amp; lyrics</b> — ambient artwork, word-by-word lyrics and glass controls.</sub>
</td>
</tr>
<tr>
<td>
  <img src="docs/images/windows/queue.png" alt="FluentMusic for Windows queue" />
  <br/><sub><b>Queue</b> — shuffle, repeat, Play next, drag to reorder and Autoplay radio.</sub>
</td>
<td>
  <img src="docs/images/windows/settings.png" alt="FluentMusic for Windows settings" />
  <br/><sub><b>Settings</b> — transparent over Mica, with Appearance, Playback, Lyrics, Videos, Account and About.</sub>
</td>
</tr>
</table>

<table>
<tr>
<td width="50%">
  <img src="docs/images/windows/desktop-mini-player.jpg" alt="FluentMusic for Windows compact Now Playing over Mica with the mini player" />
  <br/><sub><b>Compact Now Playing &amp; mini player</b> — translucent over Mica, with the always-on-top mini player beside it.</sub>
</td>
<td width="50%">
  <img src="docs/images/windows/video-lyrics.jpg" alt="FluentMusic for Windows video with synced lyrics" />
  <br/><sub><b>Videos with lyrics</b> — the video watch stage with synced words along the side.</sub>
</td>
</tr>
<tr>
<td colspan="2" align="center">
  <img src="docs/images/windows/now-playing-video.jpg" width="62%" alt="FluentMusic for Windows video Now Playing with synced lyrics" />
  <br/><sub><b>Video Now Playing</b> — a framed video stage, the transport and synced lyrics in one compact window.</sub>
</td>
</tr>
</table>

### What's in it

**Listening**

- **Home**: Play Again (the songs you just played, then radios woven from your top artists) beside
  Top Picks for You, recently played, your top artists, charts and YouTube Music's own shelves.
- **Search** for songs, albums, artists and playlists, with recent searches, or paste a YouTube or
  YouTube Music link to open it.
- **Album, artist, playlist and mood pages**, each with its own hero and track list.
- **Now Playing**: a full immersive player with the cover blurred into an ambient background, large
  artwork and transport on the left, and lyrics open by default as a cinematic pane on the right
  (or the queue panel). Glass volume, lyrics and queue pills sit under the transport.
- **Floating glass player bar** at the bottom of the window, keeping playback controls, scrubber and
  volume within reach on every page.
- **Lyrics, word by word**, from YouLyPlus, BetterLyrics and LRCLIB at once: the line being sung
  fills as it is sung, backing vocals sit under their line, a duet's second voice takes the right.
  Right-click a line to share it as an image.
- **Crossfade** of 1 to 12 seconds (repeat one included), gapless changes with it off, and
  **volume normalization** to YouTube's loudness target.
- **The queue**: shuffle, repeat, Play next, drag to reorder, and Autoplay that carries on with the
  radio of the last song.
- **Sleep timer**, and skip back and ahead by 5, 10, 15 or 30 seconds.
- **Videos** (on by default): browse and watch YouTube videos with theater and full-screen modes,
  quality, speed, chapters, SponsorBlock and picture-in-picture. A floating video bar keeps the live
  picture, play/pause and scrubber beside the sidebar while you browse, and the bottom bar returns to
  the music controls when you switch back to a song.

**Your library**

- Liked songs, saved albums, playlists and artists, and playlists of your own.
- **Downloads**: a song from its right-click menu, or a whole album or playlist, to play without a
  connection. Songs you play all the way through are kept too, under Ready Offline.
- **History** of every play by the day, and **listening stats**, both reachable from Settings.
- **Suggest less**: keep a song or an artist out of Home, mixes, radio and autoplay.
- **Back up and restore** the whole library as one file, and **import a FluentMusic for Android
  backup**.

**Connected**

- **YouTube Music**: sign in with Google to bring your liked songs, saved albums, playlists and
  artists to this PC, and keep them in step both ways. Plays heard for 15 seconds can go to the
  account's YouTube history. Signing out keeps the library here.
- **Last.fm** scrobbling, with your own API account and Last.fm's own approval page. FluentMusic
  never sees your password, and plays made offline are sent later.
- **Discord**: show what you're playing on your profile, with the cover and a link to the song.

**Windows**

- Mica, Mica Alt or Desktop Acrylic window material across the whole app, with a clean sidebar and
  Windows-native caption controls.
- A grouped **Settings** page with a categories rail: Appearance, Playback, Lyrics, Videos,
  Library & privacy, Downloads & storage, Account and About.
- Media keys and the Windows media card, the taskbar's progress and buttons, and a Jump List.
- Close to the tray and keep playing; a song notification while FluentMusic is out of sight.
- A mini player that stays on top, a choice of audio output, open at login, `fluentmusic://` links and
  the Windows share sheet.
- Ctrl + and Ctrl - scale the window's content, and Ctrl 0 puts it back to 100%; the choice is
  remembered.
- Works from the keyboard and with a screen reader; follows the system theme, accent and Energy
  Saver.
- **In-app updates**: every 2 minutes FluentMusic quietly asks GitHub for a newer Windows release.
  Settings → About has **Check now**, the automatic-check toggle, and a download → install → restart
  flow that updates portable copies in place and hands installed copies to the installer.
- Fresh-install defaults: **Mica + Acrylic**, **Liquid Glass** icons, tuned Glass Lab values, lyrics
  at 28, and Videos on.

### Windows data and privacy

Settings, library, downloads and the listening cache live in your per-user local app data,
`%LOCALAPPDATA%\FluentMusic` (the folder name is kept for compatibility with existing libraries).
Lossless (FLAC) downloads get their own folder, `%LOCALAPPDATA%\FluentMusic\flac`, named after the song.
Set `FLUENTMUSIC_DATA` to keep them somewhere else, for example beside a portable copy:

```powershell
$env:FLUENTMUSIC_DATA = 'D:\FluentMusicData'
```

Last.fm and YouTube Music sign-ins are kept in the Windows Credential Manager on that PC, never in
the data folder or a backup. The account's name and what the library last saw on YouTube Music live
in `account.json` and `account-mirror.json` in the data folder.

See [`CHANGELOG.md`](https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/blob/winui/CHANGELOG.md)
on the `winui` branch for the Windows list of changes.

---

## FluentMusic for Android

**A fast, glassmorphic YouTube Music client for Android — real shader liquid glass, built with Flutter.**

<p align="center">
  <img src="docs/images/fluentmusic-hero.webp" width="480" alt="FluentMusic for Android home, player and synced lyrics" />
</p>

<table>
<tr>
<td width="33%" align="center">
  <img src="docs/images/android/home-dark.jpg" alt="FluentMusic for Android home in dark mode" />
  <br/><sub><b>Home</b> — recently played, Music Videos, your listening stats and a glass mini player.</sub>
</td>
<td width="33%" align="center">
  <img src="docs/images/android/player.jpg" alt="FluentMusic for Android full player" />
  <br/><sub><b>Player</b> — album-art hero over an ambient backdrop, synced lyric and glass controls.</sub>
</td>
<td width="33%" align="center">
  <img src="docs/images/android/glass-menu.jpg" alt="FluentMusic for Android glass overflow menu" />
  <br/><sub><b>Glass menu</b> — Play next, queue, offline, lyrics offset and Convert to Video.</sub>
</td>
</tr>
<tr>
<td width="33%" align="center">
  <img src="docs/images/android/home-light.jpg" alt="FluentMusic for Android home in light theme" />
  <br/><sub><b>Light theme</b> — Top Picks, readable glass and the floating mini player.</sub>
</td>
<td width="33%" align="center">
  <img src="docs/images/android/explore.jpg" alt="FluentMusic for Android Explore page" />
  <br/><sub><b>Explore</b> — Music Shorts, recent searches and editorial playlists.</sub>
</td>
<td width="33%" align="center">
  <img src="docs/images/android/library.jpg" alt="FluentMusic for Android Library page" />
  <br/><sub><b>Library</b> — listening time, downloads, local music and playlists.</sub>
</td>
</tr>
</table>

### What's in it

<table>
<tr>
<td width="50%" valign="top">

**Playback & streaming**

- **YouTube Music search and streaming** with no account required.
- **Zen Music fast path** — tokenless native identities answer first for the common case.
- **Full fallback ladder** — BotGuard tokens, TV/WEB_REMIX clients, loopback proxy and Cobalt last resort.
- **Optional JioSaavn cross-source fallback** when every YouTube identity refuses a track.
- **Low, Medium and High quality** — 96, 160 and 320 kbps.
- **Gapless playback** and **0–12 second crossfade**.
- **In-app equalizer** with bass, virtualizer and frequency bands.
- **Speed & pitch controls** with live sliders and presets.
- **Sleep timer** and per-track stop options.
- **Background playback** through a proper Android media session.
- **Android Auto** media browser support.
- **Offline downloads** and a smart audio cache for instant replay.
- **Stream diagnostics** showing which client answered and where bytes came from.

</td>
<td width="50%" valign="top">

**Player & lyrics**

- **Real liquid-glass UI** — shader refraction, specular highlights and chromatic dispersion.
- **Mornye and Material app styles**, switchable at runtime.
- **Three player backgrounds** — Cinematic, Album Art and Blurred Album Art.
- **Light, dark and system themes** with optional OLED pure black.
- **Glass Lab** for live tuning of distortion, refraction, tint and more.
- **Apple Music-style glowing lyrics** with active-line focus.
- **Word-by-word karaoke tracking** for supported providers.
- **Tap-to-seek lyrics** and ±250 ms timing adjustment.
- **Eleven configurable lyrics providers** with enable/disable and priority ordering.
- **Readable in light mode** — menus, controls and lyrics follow the active theme.
- **Album-art hero transition** from the mini-player into the full player.

</td>
</tr>
<tr>
<td width="50%" valign="top">

**Library & discovery**

- **Home shelves** for Quick Picks, Recommended, Listen Again, Speed Dial and Forgotten Favourites.
- **Time Machine** with monthly and yearly listening recaps.
- **Search** with queue playback or related-song playback.
- **Artist pages** with albums, singles, top songs and suggested artists.
- **Radio stations** for lean-back listening.
- **Playlists and folders** with custom covers and descriptions.
- **Liked songs**, offline playlists and playlist sharing.
- **Spotify playlist import** through a CSV export.
- **Listening stats** for top songs, artists and history.
- **Shareable recap cards** for your listening year.
- **First-run welcome setup** for theme, language, glass quality and update preferences — existing libraries skip it automatically, and guest/local mode stays the default.

</td>
<td width="50%" valign="top">

**Account, sync & privacy**

- **No account required** — the local profile is a first-class experience.
- **Optional YouTube Music sign-in** through Google's own page in an isolated WebView.
- **Library + portable settings sync** for playlists, liked songs, listening history and safe preferences (theme, language, lyrics, playback and update choices).
- **Account-powered Home shelves** merged with the local library.
- **Experimental account playback**, off by default and flag-gated, with anonymous fallback.
- **Zip backup export/import** matching the Windows/Android backup format (`.zip`), plus legacy `.json` snapshot import — library + portable settings in one file.
- **Full Hive backup and restore** for user data and settings.
- **Optional Supabase cloud sync** using build-time keys — never shipped in the repo. Release workflows forward optional `SUPABASE_URL` / `SUPABASE_ANON_KEY` values when configured.
- **In-app Android updates** — checks immediately on every open/resume and every 2 minutes while online, downloads the APK with live progress, resume and retry, then hands it to Android's installer (Settings → Updates; F-Droid builds stay manual).
- **Search history toggle**, pause-on-disconnect and auto-resume controls.
- **Provider attribution** preserved in the lyrics UI and third-party notices.

</td>
</tr>
</table>

### Lyrics providers

FluentMusic ships a configurable provider chain. Enable only what you trust, then reorder providers to decide who gets asked first.

**BetterLyrics · BetterLyrics Portato · YouLy+ · Binimum · LRCLIB · KuGou · Megalobiz · SimpMusic · Unison · YouTube Subtitle · YouTube Music**

Attribution for Unison and the other providers appears under the lyrics and in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md). Lyrics remain the property of their authors and rights holders; FluentMusic only displays them for personal playback.

### Optional cloud sync

Cloud sync is disabled unless the build is given Supabase credentials:

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://your-project.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=your-anon-key
```

Without those values, every local feature still works and the app stays on the local profile. For release builds, set the repository variable `SUPABASE_URL` and secret `SUPABASE_ANON_KEY` in GitHub Actions (or pass `--dart-define-from-file` with an untracked file). Only the anon key belongs in a client build — never a service-role key.

Sync merges library lists by union (local wins on id collisions) and does not propagate deletions across devices. Portable settings use last-write-wins timestamps, so a change made on one device recent enough to be newer than the other device's copy is adopted on the next sync. Account tokens, proxy settings and device-local state are never synced.

**Cross-device backup:** Settings → Account → Data & Backup exports `fluentmusic-backup-*.zip`, readable by FluentMusic for Windows (`manifest.json`, `profile-data.json`, `files/playlists/*.json`, `preferences.json`) and by Flutter. Import accepts both `.zip` backups and legacy `.json` snapshots; other devices merge into the local library.

### Android requirements

Android **7.0 (API 24)** or newer. The released universal APK covers ARM and ARM64 phones. For playback bugs, include your app version, Android version, device model and any relevant details from **Settings → Playback → Stream Diagnostics**. Please do not paste cookies, API keys or other private account data into an issue.

---

## Under the hood

<table>
<tr>
<th width="20%"></th>
<th width="40%">FluentMusic for Windows</th>
<th width="40%">FluentMusic for Android</th>
</tr>
<tr>
<td><b>App</b></td>
<td>C# · .NET 10 · WinUI 3 · Windows App SDK</td>
<td>Flutter 3.47.9 · Dart 3.13 · Riverpod 3</td>
</tr>
<tr>
<td><b>UI</b></td>
<td>WinUI 3 Fluent surfaces, Mica / Mica Alt / Desktop Acrylic, <a href="https://github.com/Millennium-Science-Technology-R-D-Inst/WinUI.Composition.Hlsl">WinUI.Composition.Hlsl</a> optical liquid glass</td>
<td>Shader-based <code>liquid_glass_widgets</code> 1.17.5 + <code>liquid_glass_easy</code>, Mornye and Material styles</td>
</tr>
<tr>
<td><b>Engine</b></td>
<td><code>FluentMusic.Core</code>: InnerTube client, parsers, audio transport, library, lyrics, downloads, Last.fm, Discord and YouTube Music account</td>
<td><code>just_audio</code> · <code>audio_service</code> · <code>media_kit</code> · InnerTube clients, loopback range proxy and BotGuard WebView</td>
</tr>
<tr>
<td><b>Source</b></td>
<td><a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/tree/winui"><code>winui</code> branch</a></td>
<td><a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter"><code>main</code> branch</a></td>
</tr>
</table>

---

## Build from source

### FluentMusic for Windows

You need Windows 11 (22H2 or newer) and the [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0). The Windows source is on the `winui` branch:

```powershell
git clone -b winui https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter.git FluentMusic-Windows
cd FluentMusic-Windows
dotnet build src\FluentMusic\FluentMusic.csproj -p:Platform=x64
dotnet test tests\FluentMusic.Core.Tests
```

The app is unpackaged and self-contained and runs straight from
`src\FluentMusic\bin\x64\Debug\net10.0-windows10.0.26100.0\FluentMusic.exe`.

The release artifacts — the portable zip, the MSI, and the `setup.exe` bundle — come from one script. The MSI is built with the [WiX Toolset](https://wixtoolset.org)
(`dotnet tool install --tool-path <path> wix --version 5.0.2`), from `installer/FluentMusic.wxs`; the single-file setup is the Burn bundle in `installer/Bundle.wxs`.

```powershell
.\scripts\build-release.ps1
.\scripts\build-release.ps1 -CertificateThumbprint <thumbprint>
```

### FluentMusic for Android

Requirements: Flutter **3.47.9** stable (or the version pinned in `pubspec.yaml`), Dart **3.13+**, JDK **17**, and Android SDK **36** with build tools.

```bash
git clone https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter.git
cd FluentMusic-WinUI-Flutter
flutter pub get
flutter test
flutter build apk --release --android-skip-build-dependency-validation
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. The workflow at [`.github/workflows/build-apk.yml`](.github/workflows/build-apk.yml) runs analysis and tests, builds the universal APK, and publishes a GitHub Release when a `v*` tag is pushed (Windows desktop builds are released separately from the native WinUI app):

```bash
git tag -a v1.5.10 -m "FluentMusic v1.5.10"
git push origin v1.5.10
```

A smaller ARM64-only workflow is also available from the Actions tab.

---

## Repository layout

<a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter"><b><code>main</code> — Flutter app</b></a>

| Path | What it is |
|---|---|
| `lib/` | Flutter app: Mornye player, screens, Glass Lab, lyrics, streaming, downloads, accounts and sync. |
| `packages/` | Vendored and patched Flutter packages. |
| `assets/` | Icons, fonts, lottie files and BotGuard page. |
| `android/`, `windows/`, `linux/` | Platform runners. |
| `docs/images/` | README artwork, including the Windows app screenshots. |
| `test/` | Unit and widget tests. |
| `.github/workflows/` | CI: analysis, universal APK and Android releases. |

<a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/tree/winui"><b><code>winui</code> — native Windows app</b></a>

| Path | What it is |
|---|---|
| `src/FluentMusic` | The WinUI 3 app: shell, pages, playback, lyrics, downloads, system integration. |
| `src/FluentMusic.Core` | The engine: InnerTube client, parsers, audio transport and store, library, lyrics, downloads, Last.fm, Discord and the YouTube Music account. |
| `installer/` | WiX project for the MSI and the Burn `setup.exe` bundle. |
| `scripts/build-release.ps1` | One-command release build for the portable ZIP, MSI and setup.exe. |
| `tests/FluentMusic.Core.Tests` | Offline tests, driven by recorded responses in `Fixtures`. |
| `design/` | Icon sources and FluentMusic design assets. |
| `Screenshots/` | Windows app screenshots. |

The Windows engine talks to YouTube's InnerTube endpoints directly. Responses are recorded into fixtures and the parsers are written against those, so the test suite runs offline and needs no account.

---

## Credits

FluentMusic is developed by **[jaypakash sahu](https://github.com/ks3695602-sys)**.

FluentMusic for Windows is built on the open-source [FluentMusic for Windows](https://github.com/Ivorisnoob/koda-windows) engine and shell by Ivorisnoob, also GPL-3.0. Its internal project namespaces, the `%LOCALAPPDATA%\FluentMusic` data folder, the `fluentmusic://` protocol and the `FluentMusic.Desktop` app identity are kept for compatibility with existing libraries and shortcuts.

FluentMusic for Android exists because of these projects and communities:

- **[Musify](https://github.com/gokadzev/Musify)** by Valeri Gokadze — the audio core and foundation FluentMusic grew from.
- **[BitChord](https://github.com/kushagrasinghx/BitChord)** by Kushagra Singh — reference for the InnerTube client catalog, BotGuard/PO-token flow and ArchiveTune lyrics modules.
- **[Mornye](https://github.com/mornyeapp/Mornye)** — reference for the player stage, lyric presentation and multi-client stream ladder.
- **[ZenMusic](https://github.com/vorlon-dev/Zen-music)** — the tokenless stream resolver fast path.
- **[Gyawun Music](https://github.com/sheikhhaziq/gyawun_music)** — reference for the bounded-range retry policy.
- **[liquid_glass_widgets](https://github.com/sdegenaar/liquid_glass_widgets)** — the real shader-based liquid-glass toolkit, vendored and patched for FluentMusic.
- **[flutter_lyric](https://pub.dev/packages/flutter_lyric)**, **[just_audio](https://pub.dev/packages/just_audio)**, **[audio_service](https://pub.dev/packages/audio_service)** and the wider Flutter community.
- **[WinUI.Composition.Hlsl](https://github.com/Millennium-Science-Technology-R-D-Inst/WinUI.Composition.Hlsl)** by Millennium Science Technology R&D Inst (MIT) — the real optical liquid glass on the Windows floating player capsule.

### Lyrics and metadata

Thanks to **[BetterLyrics](https://github.com/better-lyrics/better-lyrics)**, **[YouLy+](https://github.com/ibratabian17/YouLyPlus)**, **[Binimum](https://lyrics-api.binimum.org)**, **[LRCLIB](https://lrclib.net)**, **[SimpMusic](https://github.com/maxrave-dev/SimpMusic)**, **[Unison](https://unison.betterlyrics.org)**, **[KuGou](https://www.kugou.com)**, **[Megalobiz](https://www.megalobiz.com)** and **YouTube Music** for the lyrics and metadata that make the experience possible.

Lyrics remain the property of their authors and rights holders. FluentMusic only displays them for personal playback and does not redistribute lyric files. The complete licences, attribution requirements and service notes are in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

---

## Disclaimer

FluentMusic is an independent, community-driven third-party audio player. It is **not associated with Google LLC, YouTube, YouTube Music, Spotify, JioSaavn, Last.fm, Discord, or any of their parent companies**.

- **No media hosting.** FluentMusic does not host, upload or store copyrighted music files. It acts as an interface to public, public-facing or user-authenticated APIs, and to media the user already has access to.
- **Personal use.** The project is intended for personal research, education and fair use. You are responsible for ensuring that your usage complies with your local copyright laws and the terms of service of the sources you access.
- **Unofficial endpoints.** Fallback bridges, cross-source search and lyrics providers are third-party services. They can change, rate-limit or disappear at any time. FluentMusic does not guarantee availability.
- **Account playback is experimental.** YouTube's BotGuard/PO-token requirements can cause signed-in playback to fall back to the anonymous stream. That fallback is expected, not an error.
- **Copyleft.** FluentMusic is free software under GPLv3. The licence does not let anyone forbid others from selling or redistributing copies, but any distribution must include the corresponding source under the same licence.

---

## License

FluentMusic is licensed under the **GNU General Public License v3.0 (GPL-3.0)**. See [`LICENSE`](LICENSE) for the full text.

If you distribute a modified build, you must make the corresponding source available under the same licence. Third-party notices are in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

---

<div align="center">

**Found a bug or have an idea?**

[**Report a bug**](https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/issues) · [**Request a feature**](https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/issues) · [**View releases**](https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases)

<sub>Built with WinUI 3 and Flutter. Designed for the joy of listening.</sub>

<br/><br/>

<a href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter">
  <img src="https://img.shields.io/badge/Star%20FluentMusic-on%20GitHub-181717?style=for-the-badge&labelColor=0d1117&logo=github&logoColor=white" alt="Star FluentMusic on GitHub" />
</a>

</div>
