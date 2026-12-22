using System;
using System.IO;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;

namespace FluentMusic;

/// <summary>
/// The app: where the data lives, what the listener has chosen, and the window.
///
/// The settings live in the engine (<see cref="FluentMusic.Core.Settings"/>) so the engine
/// can read them too - the lyrics services, the cache limit, the history. The shell
/// only writes them.
/// </summary>
public partial class App : Application
{
    public static MainWindow? Shell { get; private set; }

    /// <summary>The bundled CupertinoIcons face (see Assets/Fonts/NOTICE.txt).</summary>
    public static FontFamily IconFont { get; } = new("ms-appx:///Assets/Fonts/FluentMusicIcons.ttf#FluentMusic Icons");

    /// <summary>Where the app keeps its state: the engine's path, one source of truth.</summary>
    public static string DataDirectory { get; } = FluentMusic.Core.DataPaths.Root;

    /// <summary>The audio byte store under the data root's audio folder - the CachingLoader
    /// transport keeps every byte that streams through, so a song played before starts from the file.</summary>
    public static FluentMusic.Core.Storage.AudioStore AudioStore { get; } =
        new(Path.Combine(DataDirectory, "audio"))
        {
            // How much is kept for songs played from the network is the listener's choice.
            CacheLimit = (long)FluentMusic.Core.Settings.Current.CacheLimit,
        };

    /// <summary>Songs the listener downloaded, and the work of fetching them, two at a time.</summary>
    public static FluentMusic.Core.Storage.Downloads Downloads { get; } = new(
        AudioStore,
        (id, cancellation) => FluentMusic.Services.EngineHost.Music.StreamAsync(id, cancellation),
        id => FluentMusic.Services.EngineHost.Music.StreamFailedAsync(id));

    /// <summary>Scrobbling to Last.fm: the queue in the data root, the sign-in in the Windows
    /// Credential Manager, so neither a copied data folder nor a backup carries the account.</summary>
    public static FluentMusic.Core.LastFm.LastFm LastFm { get; } =
        new(DataDirectory, new FluentMusic.Interop.CredentialStore("FluentMusic/Last.fm"));

    /// <summary>The playing song on the listener's Discord profile.</summary>
    public static FluentMusic.Core.Discord.DiscordPresence Discord { get; } = new();

    /// <summary>Likes, saved collections, history, stats: library.json in the data root.</summary>
    public static FluentMusic.Core.Library Library { get; } = new(FluentMusic.Services.Profiles.ActiveFolder);

    /// <summary>The YouTube Music account: the session in the Windows Credential Manager, and
    /// the library's sync with it.</summary>
    public static FluentMusic.Core.YouTubeAccount Account => FluentMusic.Services.EngineHost.Account;

    /// <summary>Close-to-tray: shipped ON; the settings file holds the listener's choice.</summary>
    public static bool CloseToTray => FluentMusic.Core.Settings.Current.CloseToTray;

    /// <summary>App volume 0..100, remembered across launches with the shell settings.</summary>
    public static double Volume => FluentMusic.Core.Settings.Current.Volume;

    public static FluentMusic.Core.Song[] MixSongs { get; set; } = [];

    /// <summary>The listener's settings.</summary>
    public static FluentMusic.Core.Settings Settings => FluentMusic.Core.Settings.Current;

    /// <summary>The app's own updater: GitHub releases, checks every two minutes, installs
    /// a new build from inside Settings or the shell.</summary>
    public static FluentMusic.Services.UpdateService Updates { get; } =
        FluentMusic.Services.UpdateService.Current;

    public App()
    {
        // Before any window exists: the shell reads the app identity when the
        // media card binds, and an unnamed card says "Unknown app".
        FluentMusic.Interop.AppIdentity.Register();

        InitializeComponent();

        // The toast channel registers before any activation is read: a notification
        // clicked while FluentMusic was closed arrives through NotificationInvoked.
        FluentMusic.Interop.Notifications.Initialize();

        // A crash leaves its real reason in the crash log (the Windows event log only shows 0xc000027b).
        UnhandledException += (_, e) => WriteCrash($"{e.Message}\n{e.Exception}");
        DebugSettings.XamlResourceReferenceFailed += (_, e) => WriteCrash($"resource: {e.Message}");
        DebugSettings.BindingFailed += (_, e) => System.Diagnostics.Debug.WriteLine(e.Message);

        // The stream sidecar exits with the app; stop it explicitly on a clean exit too.
        AppDomain.CurrentDomain.ProcessExit += (_, _) =>
        {
            FluentMusic.Services.PotSidecar.Stop();
            FluentMusic.Services.UpdateService.Current.Stop();
        };
    }

    /// <summary>The window is going away: stop pointing the shell at it, so a closed
    /// window is not kept alive by the app.</summary>
    internal static void ForgetShell(MainWindow window)
    {
        if (ReferenceEquals(Shell, window))
        {
            Shell = null;
        }
    }

    public static void SetCloseToTray(bool value) =>
        Settings.Update(s => s.CloseToTray = value);

    public static void SetVolume(double value) =>
        Settings.Update(s => s.Volume = Math.Clamp(value, 0, 100));

    private static void WriteCrash(string text)
    {
        try
        {
            File.AppendAllText(Path.Combine(DataDirectory, "crash.txt"), $"--- {DateTime.Now:yyyy-MM-dd HH:mm:ss}\n{text}\n");
        }
        catch (Exception)
        {
            // Nothing more to do while going down.
        }
    }

    /// <summary>A failure the shell caught and carried on from: the page, the file, the reason.</summary>
    internal static void WriteError(string source, Exception error) => WriteCrash($"{source}\n{error}");

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        // Shell integration that must exist before the first window: the Run entry
        // follows the listener's setting, and fluentmusic:// links point at this build.
        FluentMusic.Interop.Startup.Sync();
        FluentMusic.Interop.ProtocolActivation.Register();

        // The loopback token + signed-in stream sidecar starts warming while the window loads.
        FluentMusic.Services.PotSidecar.EnsureStarted();

        Shell = new MainWindow();
        Shell.Activate();
        FluentMusic.Helpers.ShellChrome.ApplyTheme();

        // The app's own updater: asks GitHub shortly after launch and then every two
        // minutes, so a new Windows release is offered while the app is still open.
        Updates.Start();

        // Downloads the last session left unfinished carry on, now the window is up.
        Downloads.Start();

        // Last.fm hears what plays: a play is announced when its sound starts and queued once
        // enough of it was heard. Pausing listening history pauses scrobbling too.
        var playback = FluentMusic.Playback.PlaybackService.Instance;
        playback.ItemStarted += item => LastFm.Started(item.Id, item.Song);
        playback.ItemHeard += (item, seconds) => LastFm.Heard(seconds, item.Id, item.Song);
        LastFm.IsPaused = !Settings.SavesListeningHistory;
        Settings.Changed += settings => LastFm.IsPaused = !settings.SavesListeningHistory;
        LastFm.SyncSoon();

        // The YouTube Music account: the saved session signs requests, the library follows the
        // account, and a play heard for a while goes to the account's YouTube history.
        var account = FluentMusic.Services.EngineHost.Account;
        playback.ItemHeard += (item, seconds) =>
            account.ItemHeard(item.Id, item.Song.Id, item.Song.Duration, seconds);
        account.Changed += () => Shell?.DispatcherQueue.TryEnqueue(FluentMusic.Services.Profiles.FollowAccount);
        account.Start();
        FluentMusic.Services.Profiles.FollowAccount();

        // The resolver's first request pays for the session and YouTube's player script:
        // warm it with the saved account while the listener is still browsing, and resolve
        // the queue's song ahead so pressing Play does not wait for either.
        _ = FluentMusic.Services.EngineHost.Music.WarmStreamsAsync(playback.CurrentSong?.Id);
        account.Changed += () =>
            _ = FluentMusic.Services.EngineHost.Music.WarmStreamsAsync(playback.CurrentSong?.Id);

        // The Discord card follows what plays; it only shows while the listener has it on and
        // listening history is on.
        void ShareOnDiscord() => Discord.Update(
            Settings.SharesOnDiscord && Settings.SavesListeningHistory,
            playback.CurrentSong is { } song
                ? FluentMusic.Core.Discord.DiscordNowPlaying.Of(song, playback.DurationSeconds, playback.PositionSeconds, playback.IsPlaying)
                : null);
        playback.TrackChanged += ShareOnDiscord;
        playback.PlayStateChanged += ShareOnDiscord;
        playback.PositionTick += ShareOnDiscord;
        Settings.Changed += _ => ShareOnDiscord();
        ShareOnDiscord();

        // A cold fluentmusic:// launch or a Jump List task carries its argument on this
        // process's command line.
        if (FluentMusic.Interop.SingleInstance.StartupArguments.Count > 0)
        {
            HandleArguments(Shell, FluentMusic.Interop.SingleInstance.StartupArguments);
        }

        // A second launch (taskbar, Start, Search, fluentmusic://) is redirected here by
        // Program/SingleInstance: show the window the listener already has. The
        // callback arrives on a pool thread, so everything UI happens on ours.
        var dispatcher = Microsoft.UI.Dispatching.DispatcherQueue.GetForCurrentThread();
        FluentMusic.Interop.SingleInstance.SetHandler(() => dispatcher.TryEnqueue(() =>
        {
            Shell?.ShowFromTray();
            var pending = FluentMusic.Interop.SingleInstance.TakePendingArguments();
            if (pending.Length > 0 && Shell is { } shell)
            {
                HandleArguments(shell, pending);
            }
        }));
    }

    /// <summary>Shell activations that arrive as arguments: Jump List tasks and fluentmusic:// links.</summary>
    private static void HandleArguments(MainWindow shell, System.Collections.Generic.IReadOnlyList<string> args)
    {
        FluentMusic.Interop.JumpList.Handle(shell, args);
        FluentMusic.Interop.ProtocolActivation.Handle(shell, args);
    }
}
