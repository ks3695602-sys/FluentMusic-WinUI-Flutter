<p align="center">
  <img src="src/FluentMusic/Assets/icon.png" width="120" alt="FluentMusic logo"/>
</p>

<h1 align="center">FluentMusic for Windows</h1>

<p align="center">
  <b>A native Windows music player, powered by YouTube Music.</b>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-11-0078D4?style=for-the-badge&logo=windows&logoColor=white" alt="Windows 11"/>
  <img src="https://img.shields.io/badge/.NET-10-512BD4?style=for-the-badge&logo=dotnet&logoColor=white" alt=".NET 10"/>
  <img src="https://img.shields.io/badge/WinUI%203-6750A4?style=for-the-badge&logo=windows&logoColor=white" alt="WinUI 3"/>
  <img src="https://img.shields.io/badge/license-GPL--3.0-8B4513?style=for-the-badge&label=license" alt="GPL-3.0 license"/>
</p>

FluentMusic for Windows is the Windows member of the FluentMusic family, built with Windows' own
design system: WinUI 3, Fluent, Mica/Acrylic, and the Windows shell's own surfaces. It shares its
engine and design language with [FluentMusic for Android / Flutter](https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter).

No official YouTube API key, no ads in the app, and signing in to YouTube Music is optional.

## What's in it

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

See [CHANGELOG.md](CHANGELOG.md) for the list of changes.

## Where your data lives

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

## Building from source

You need Windows 11 (22H2 or newer) and the [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0).

```powershell
dotnet build src\FluentMusic\FluentMusic.csproj -p:Platform=x64
dotnet test tests\FluentMusic.Core.Tests
```

The app is unpackaged and self-contained and runs straight from
`src\FluentMusic\bin\x64\Debug\net10.0-windows10.0.26100.0\FluentMusic.exe`.

The release artifacts - the portable zip, the MSI, the `setup.exe` bundle, and the MSIX when a
signing certificate is given - come from one script. The MSI is built with the
[WiX Toolset](https://wixtoolset.org) (`dotnet tool install --tool-path <path> wix --version 5.0.2`),
from `installer/FluentMusic.wxs`; the single-file setup is the Burn bundle in `installer/Bundle.wxs`.

```powershell
.\scripts\build-release.ps1
.\scripts\build-release.ps1 -CertificateThumbprint <thumbprint>
```

## Repository layout

| Path | What it is |
|---|---|
| `src/FluentMusic` | The WinUI 3 app: shell, pages, playback, lyrics, system integration. |
| `src/FluentMusic.Core` | The engine: InnerTube client, parsers, audio transport and store, library, lyrics, downloads, Last.fm, Discord, and the YouTube Music account. |
| `tests/FluentMusic.Core.Tests` | Offline tests, driven by recorded responses in `Fixtures`. |
| `installer` | The WiX project for the MSI. |
| `scripts` | The release build script. |
| `design` | Icon sources and the FluentMusic design assets. |

The engine talks to YouTube's InnerTube endpoints directly. Responses are recorded into fixtures
and the parsers are written against those, so the test suite runs offline and needs no account.

## Credits and license

FluentMusic for Windows is licensed under **GPL-3.0** (see [LICENSE](LICENSE)) and is built on the
open-source [FluentMusic for Windows](https://github.com/Ivorisnoob/koda-windows) engine and shell by
Ivorisnoob, also GPL-3.0. Original FluentMusic is by
[jaypakash sahu](https://github.com/ks3695602-sys). The internal project namespaces, the
`%LOCALAPPDATA%\FluentMusic` data folder, the `fluentmusic://` protocol and the `FluentMusic.Desktop` app identity are
kept for compatibility with existing libraries and shortcuts.

FluentMusic is an independent project and is not affiliated with Google, YouTube, Last.fm or Discord.

Real optical liquid glass on the floating player capsule is rendered with
[WinUI.Composition.Hlsl](https://github.com/Millennium-Science-Technology-R-D-Inst/WinUI.Composition.Hlsl)
by Millennium Science Technology R&D Inst (MIT); see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
