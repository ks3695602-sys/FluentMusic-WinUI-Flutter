using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using FluentMusic.Controls;
using FluentMusic.Helpers;
using WindowMaterial = FluentMusic.Core.WindowMaterial;
using FluentMusic.Interop;
using FluentMusic.Pages;
using FluentMusic.Playback;
using FluentMusic.Services;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Input;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Animation;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics;
using Windows.Media;
using CoreVirtualKeyStates = Windows.UI.Core.CoreVirtualKeyStates;
using VirtualKey = Windows.System.VirtualKey;
using VirtualKeyModifiers = Windows.System.VirtualKeyModifiers;
using YouTubeLink = FluentMusic.Core.YouTubeLink;

namespace FluentMusic;

public sealed partial class MainWindow : Window
{
    private static MainWindow? _current;

    private const int MinWindowDipWidth = 700;
    private const int MinWindowDipHeight = 520;

    /// <summary>The steps Ctrl + and Ctrl - walk through; 1 is 100%. The bottom of the
    /// range is for very large displays, where the window has room for a lot more.</summary>
    private static readonly double[] ZoomSteps = [0.2, 0.25, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5];

    /// <summary>The title bar is the standard Windows height. Its caption buttons are
    /// drawn by Windows and cannot be made smaller, so this is the floor.</summary>
    private const double TitleBarHeight = 32;

    /// <summary>The title bar's own content follows the UI zoom, but not below 75%:
    /// a back button and a search field still have to be usable.</summary>
    private const double TitleBarMinScale = 0.75;

    private TrayIconHost? _tray;
    private Taskbar? _taskbar;
    private MiniPlayerWindow? _mini;
    private string? _appliedWindowIcon;
    private string? _appliedTrayIcon;
    private string? _appliedTitleIcon;
    private readonly SmtcController _smtc = new();
    private nint _previousWndProc;
    private bool _placementApplied;
    private bool _scrubbing;
    private bool _suppressVolumePersistence;
    private string? _currentTag;
    private string? _notifiedSongId;
    private DispatcherQueueTimer? _volumeSaveTimer;
    private DispatcherQueueTimer? _statusTimer;
    private DispatcherQueueTimer? _suggestTimer;
    private CancellationTokenSource? _suggestCancel;
    private YouTubeLink? _linkSuggestion;
    private DispatcherQueueTimer? _zoomTimer;
    private double _zoom = 1;
    private double _titleScale = 1;
    private bool _shutdown;

    private delegate nint WndProc(nint hwnd, uint msg, nint wParam, nint lParam);
    private static readonly WndProc SubclassedProc = OnWndProc;

    private PlaybackService Playback => PlaybackService.Instance;

    private VideoPlaybackService Video => VideoPlaybackService.Instance;

    private bool _videoScrubbing;
    private bool _videoFullScreen;
    private bool _nowPlayingOpen;
    private string? _sidebarVideoId;
    private string? _dismissedUpdate;

    /// <summary>Whether the current song's music video owns the transport right now.</summary>
    private bool VideoIsMedia => VideoSession.IsCurrentSong(Playback.CurrentSong);

    /// <summary>Whether the listener is hearing the video rather than the song.</summary>
    private bool IsPlayingNow => VideoIsMedia ? Video.IsPlaying : Playback.IsPlaying;

    /// <summary>Drops the song's video session without touching a video opened from the Videos tab.</summary>
    private void StopSessionVideo(bool resumeMusic = true)
    {
        if (VideoSession.SongId is not null || VideoSession.VideoId is not null)
        {
            VideoSession.Stop(resumeMusic);
        }
    }

    /// <summary>Plays or pauses whatever is heard: the song's music video if it has one, else the song.</summary>
    private void TogglePlayback()
    {
        if (VideoIsMedia)
        {
            Video.TogglePlay();
        }
        else
        {
            Playback.Toggle();
        }
    }

    private void SkipPreviousTrack()
    {
        StopSessionVideo(resumeMusic: true);
        _ = Playback.PreviousAsync();
    }

    private void SkipNextTrack()
    {
        StopSessionVideo(resumeMusic: false);
        _ = Playback.NextAsync();
    }

    public MainWindow()
    {
        InitializeComponent();
        _current = this;
        Capsule.Loaded += (_, _) =>
        {
            ApplyCapsuleGlassSettings();
            if (Capsule.XamlRoot is { } glassRoot)
            {
                glassRoot.Changed += (_, _) => SyncCapsuleGlassScale();
            }
        };
        CapsuleGlassLayer.ActualThemeChanged += (_, _) =>
        {
            // The theme swap hands the layer the other theme's brush; once that resource
            // lookup has settled, put the listener's Glass Lab values on the new brush.
            ApplyCapsuleGlassSettings();
            DispatcherQueue.TryEnqueue(ApplyCapsuleGlassSettings);
        };

        Title = "FluentMusic";
        // The sidebar's live Acrylic is a sibling SystemBackdropElement layer over the Mica window.
        // Thin Acrylic keeps the sidebar clear and glassy, especially in light mode, instead of
        // flattening into the default opaque acrylic wash.
        TitleBarSidebarBackdrop.SystemBackdrop = new ThinAcrylicBackdrop();
        SidebarBackdrop.SystemBackdrop = new ThinAcrylicBackdrop();
        Nav.PaneOpening += (_, _) => UpdateSidebarWidths();
        Nav.PaneOpened += (_, _) => UpdateSidebarWidths();
        Nav.PaneClosing += (_, _) => UpdateSidebarWidths();
        Nav.PaneClosed += (_, _) => UpdateSidebarWidths();
        ShellChrome.ApplyMaterial(this);

        var appWindow = AppWindow;
        appWindow.Resize(new SizeInt32(1180, 780));
        var windowIcon = AppIcons.Resolve(App.Settings.AppIconWindow);
        var trayIcon = AppIcons.Resolve(App.Settings.AppIconTray);
        appWindow.SetIcon(windowIcon.IcoPath);
        _appliedWindowIcon = windowIcon.Id;
        _appliedTrayIcon = trayIcon.Id;

        // The title bar is ours: Mica runs to the top edge, caption buttons float on it.
        // Windows' standard height is the thin one; the bar's content shrinks with the UI zoom.
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(AppTitleBar);
        appWindow.TitleBar.PreferredHeightOption = TitleBarHeightOption.Standard;
        Root.RowDefinitions[0].Height = new GridLength(TitleBarHeight);
        Root.ActualThemeChanged += (_, _) => PaintCaptionButtons();
        PaintCaptionButtons();
        AppTitleBar.SizeChanged += OnTitleBarPartsChanged;
        TitleBarContent.SizeChanged += OnTitleBarPartsChanged;
        Activated += OnActivated;

        var hwnd = WinRT.Interop.WindowNative.GetWindowHandle(this);
        WindowPlacement.Restore(hwnd);
        _previousWndProc = Win32.SetWindowLongPtr(
            hwnd, Win32.GWLP_WNDPROC, Marshal.GetFunctionPointerForDelegate(SubclassedProc));

        _smtc.Bind(hwnd, OnSmtcButton);
        _taskbar = new Taskbar(hwnd,
            SkipPreviousTrack,
            TogglePlayback,
            SkipNextTrack);

        _tray = new TrayIconHost(
            hwnd,
            trayIcon.IcoPath,
            () => IsPlayingNow ? "Pause" : "Play",
            OnTrayCommand);

        // The taskbar's Jump List: the transport without opening the window.
        JumpList.Apply(windowIcon.IcoPath);

        var dispatch = DispatcherQueue.GetForCurrentThread();
        ApplyIconSettings();
        // Energy Saver quietly stills the decorative motion; the pages that move follow it.
        EnergySaver.Watch(dispatch);
        Playback.Connect(dispatch, _smtc);
        Playback.TrackChanged += OnTrackChanged;
        Playback.QueueChanged += OnQueueModesChanged;
        Playback.PlayStateChanged += OnPlayStateChanged;
        Playback.PositionTick += OnPositionTick;
        Playback.StatusRaised += OnStatusRaised;
        Video.Connect(dispatch);
        Video.StartTimers();
        Video.Changed += () =>
        {
            VideoSession.Prune();
            dispatch.TryEnqueue(UpdateVideoBar);
            dispatch.TryEnqueue(UpdateSidebarVideo);
        };
        Video.Tick += () => dispatch.TryEnqueue(UpdateVideoBarTime);
        Scrubbing.Attach(VideoScrubber, on => _videoScrubbing = on, Video.Seek, () => Video.HasVideo);
        App.Account.Changed += () => dispatch.TryEnqueue(UpdateVideoSidebar);
        App.Settings.Changed += _ => dispatch.TryEnqueue(UpdateVideoSidebar);
        App.Settings.Changed += _ => dispatch.TryEnqueue(ApplyIconSettings);
        App.Settings.Changed += _ => dispatch.TryEnqueue(SyncVolumeFromSettings);
        App.Updates.Changed += () => dispatch.TryEnqueue(RefreshUpdateRibbon);
        UpdateVideoSidebar();
        RefreshUpdateRibbon();
        FluentMusic.Services.Profiles.Roster.Changed += () => dispatch.TryEnqueue(UpdateProfileItem);
        UpdateProfileItem();
        App.Library.Changed += () => dispatch.TryEnqueue(RefreshSidebar);
        App.AudioStore.Changed += () => dispatch.TryEnqueue(RefreshSidebar);
        App.Library.Changed += () => dispatch.TryEnqueue(UpdateLike);

        // A toast clicked while FluentMusic was closed waited for the playback service and the
        // bar's events; now its action can run against a working app.
        Notifications.Attach(this);

        Scrubbing.Attach(Scrubber, on => _scrubbing = on, seconds =>
        {
            if (VideoIsMedia)
            {
                Video.Seek(seconds);
            }
            else
            {
                Playback.SeekSeconds(seconds);
            }
        }, () => VideoIsMedia || Playback.CurrentSong is not null);
        Scrubber.ValueChanged += (_, _) =>
        {
            BarProgress.Value = Scrubber.Value;
            if (_scrubbing) ElapsedText.Text = FormatTime(Scrubber.Value);
        };

        _suppressVolumePersistence = true;
        VolumeSlider.Value = App.Volume;
        _suppressVolumePersistence = false;

        _volumeSaveTimer = dispatch.CreateTimer();
        _volumeSaveTimer.Interval = TimeSpan.FromMilliseconds(600);
        _volumeSaveTimer.IsRepeating = false;
        _volumeSaveTimer.Tick += (_, _) => App.SetVolume(VolumeSlider.Value);

        _statusTimer = dispatch.CreateTimer();
        _statusTimer.Interval = TimeSpan.FromSeconds(6);
        _statusTimer.IsRepeating = false;
        _statusTimer.Tick += (_, _) => StatusRibbon.IsOpen = false;

        _suggestTimer = dispatch.CreateTimer();
        _suggestTimer.Interval = TimeSpan.FromMilliseconds(220);
        _suggestTimer.IsRepeating = false;
        _suggestTimer.Tick += (_, _) => _ = LoadSuggestionsAsync(TitleSearch.Text);

        _zoomTimer = dispatch.CreateTimer();
        _zoomTimer.Interval = TimeSpan.FromSeconds(1.4);
        _zoomTimer.IsRepeating = false;
        _zoomTimer.Tick += (_, _) => ZoomBadge.Visibility = Visibility.Collapsed;

        ZoomHost.SizeChanged += (_, _) => ApplyZoom();
        RestoreZoom();
        ApplyTitleBarScale();

        AddShortcuts();

        ContentFrame.Navigated += OnContentNavigated;
        NavigateRoot(typeof(HomePage), null, "home");
        RefreshSidebar();

        OnTrackChanged();
        OnPlayStateChanged();

        Closed += (_, _) =>
        {
            // A WinUI app keeps its message loop (and its XAML heap) alive after the last
            // window closes; Application.Exit alone still left a windowless process behind,
            // growing by 10-24 MB a minute. Closing the window is the listener quitting:
            // clean up once, then end the process.
            try
            {
                Shutdown();
            }
            catch (Exception error)
            {
                App.WriteError("closing FluentMusic", error);
            }
            finally
            {
                Environment.Exit(0);
            }
        };
    }

    /// <summary>The window handle, for the shell integrations that need one.</summary>
    public nint Handle => WinRT.Interop.WindowNative.GetWindowHandle(this);

    // MARK: title bar

    private void PaintCaptionButtons()
    {
        var bar = AppWindow.TitleBar;
        var dark = Root.ActualTheme == ElementTheme.Dark;
        bar.ButtonBackgroundColor = Colors.Transparent;
        bar.ButtonInactiveBackgroundColor = Colors.Transparent;
        bar.ButtonForegroundColor = dark ? Colors.White : Colors.Black;
        bar.ButtonInactiveForegroundColor = dark ? Windows.UI.Color.FromArgb(0x80, 0xFF, 0xFF, 0xFF) : Windows.UI.Color.FromArgb(0x80, 0, 0, 0);
        bar.ButtonHoverBackgroundColor = dark ? Windows.UI.Color.FromArgb(0x18, 0xFF, 0xFF, 0xFF) : Windows.UI.Color.FromArgb(0x10, 0, 0, 0);
        bar.ButtonHoverForegroundColor = bar.ButtonForegroundColor;
        bar.ButtonPressedBackgroundColor = dark ? Windows.UI.Color.FromArgb(0x10, 0xFF, 0xFF, 0xFF) : Windows.UI.Color.FromArgb(0x08, 0, 0, 0);
        bar.ButtonPressedForegroundColor = bar.ButtonForegroundColor;
    }

    private void OnActivated(object sender, WindowActivatedEventArgs args)
    {
        // Windows dims an inactive window's title; ours follows. Opacity keeps this independent
        // of theme resource lookups, which can be unavailable while the shell is starting.
        AppTitle.Opacity = args.WindowActivationState == WindowActivationState.Deactivated ? 0.55 : 1;

        // SetWindowPlacement remembers the normal rectangle before the window is shown,
        // but WinUI activates it normal; the saved maximised state is applied once the
        // window is really on screen, so tearing it down starts from the same place.
        if (!_placementApplied)
        {
            _placementApplied = true;
            if (App.Settings.WindowMaximized)
            {
                (AppWindow.Presenter as OverlappedPresenter)?.Maximize();
            }
        }
    }

    /// <summary>The caption buttons' space is kept clear, and the back button and search field stay clickable.</summary>
    private void OnTitleBarPartsChanged(object sender, SizeChangedEventArgs args) => ApplyTitleBarScale();

    private void UpdateTitleBarRegions()
    {
        if (AppTitleBar.XamlRoot is null)
        {
            return;
        }

        var scale = AppTitleBar.XamlRoot.RasterizationScale;
        // The title bar content lays out at the room divided by the title scale, then is
        // scaled back up, so its insets are in that layout space too.
        LeftInset.Width = new GridLength(AppWindow.TitleBar.LeftInset / scale / _titleScale);
        RightInset.Width = new GridLength(AppWindow.TitleBar.RightInset / scale / _titleScale);

        var rects = new List<RectInt32>();
        foreach (var element in new FrameworkElement[] { BackButton })
        {
            var bounds = element.TransformToVisual(null).TransformBounds(new Windows.Foundation.Rect(0, 0, element.ActualWidth, element.ActualHeight));
            rects.Add(new RectInt32(
                (int)Math.Round(bounds.X * scale), (int)Math.Round(bounds.Y * scale),
                (int)Math.Round(bounds.Width * scale), (int)Math.Round(bounds.Height * scale)));
        }

        InputNonClientPointerSource.GetForWindowId(AppWindow.Id).SetRegionRects(NonClientRegionKind.Passthrough, [.. rects]);
    }

    // MARK: sidebar material & floating bars

    /// <summary>Mica + Acrylic: the sidebar gets its own Acrylic surface over the Mica window,
    /// reaching the top edge behind the title bar so it reads as one sheet.</summary>
    public void ApplySidebarMaterial()
    {
        var on = App.Settings.WindowMaterial == WindowMaterial.MicaAcrylic;
        var visibility = on ? Visibility.Visible : Visibility.Collapsed;
        SidebarMaterialLayer.Visibility = visibility;
        TitleBarSidebarMaterial.Visibility = visibility;
        UpdateSidebarWidths();
    }

    /// <summary>Keeps the Acrylic sidebar layer, the title bar strip, the floating capsule and
    /// the video bar in step with the NavigationView pane opening and closing.</summary>
    private void UpdateSidebarWidths()
    {
        if (SidebarMaterialLayer is null || PlayerBar is null)
        {
            return;
        }

        var open = Nav.IsPaneOpen && Nav.IsPaneVisible;
        var width = open ? Nav.OpenPaneLength : 0;
        SidebarMaterialLayer.Width = width;
        // The title bar sits outside the zoomed content, so its sidebar strip is wider in
        // layout space to cover the same screen width as the zoomed pane below.
        TitleBarSidebarMaterial.Width = width * _zoom;
        PlayerBar.Margin = new Thickness(width, 0, 0, 18);
        VideoBar.Margin = new Thickness(width, 0, 0, 18);
        UpdateSidebarVideo();
    }

    // MARK: navigation

    public void NavigateTo(Type page, object? parameter = null)
    {
        CloseNowPlaying();
        if (page == typeof(SearchPage) && ContentFrame.Content is SearchPage open && parameter is string query)
        {
            open.Search(query);
            return;
        }

        try
        {
            // Pages cut straight over; no entrance slide, so switching feels instant.
            ContentFrame.Navigate(page, parameter, new SuppressNavigationTransitionInfo());
        }
        catch (Exception error)
        {
            App.WriteError($"Could not open {page.Name}", error);
            Note($"{page.Name} couldn't open. The reason was written to crash.txt.");
            if (_currentTag is { } current)
            {
                SelectTag(current);
            }
        }
    }

    /// <summary>A sidebar section's own page: what is behind it is dropped, so Back stops here.</summary>
    /// <param name="fresh">Open it again even if it's already showing: a new profile's Home.</param>
    public void NavigateRoot(Type page, object? parameter = null, string? tag = null, bool fresh = false)
    {
        CloseNowPlaying();
        if (!fresh && tag is not null && tag == _currentTag && !ContentFrame.CanGoBack && ContentFrame.CurrentSourcePageType == page)
        {
            return;
        }

        try
        {
            ContentFrame.Navigate(page, parameter, new SuppressNavigationTransitionInfo());
            ContentFrame.BackStack.Clear();
            ContentFrame.ForwardStack.Clear();
            // Navigated is raised during Navigate, before the stack is cleared: without this
            // the button stays lit on a section's first page with nowhere to go.
            UpdateBackButton();
        }
        catch (Exception error)
        {
            App.WriteError($"Could not open {page.Name}", error);
            Note($"{page.Name} couldn't open. The reason was written to crash.txt.");
            if (_currentTag is { } current)
            {
                SelectTag(current);
            }
        }
    }

    private void OnNavItemInvoked(NavigationView sender, NavigationViewItemInvokedEventArgs args)
    {
        if (args.IsSettingsInvoked)
        {
            NavigateRoot(typeof(SettingsPage), null, "settings");
            return;
        }

        var tag = (args.InvokedItemContainer as NavigationViewItem)?.Tag as string;
        switch (tag)
        {
            case "home":
                NavigateRoot(typeof(HomePage), null, tag);
                break;
            case "browse":
                NavigateRoot(typeof(BrowsePage), null, tag);
                break;
            case "search":
                ShowSearch();
                break;
            case "recent":
            case "liked":
            case "downloads":
            case "offline":
                NavigateRoot(typeof(SongsPage), tag, tag);
                break;
            case "history":
                NavigateRoot(typeof(HistoryPage), null, tag);
                break;
            case "albums":
            case "playlists":
            case "artists":
                NavigateRoot(typeof(LibraryGridPage), tag, tag);
                break;
            case "stats":
                NavigateRoot(typeof(StatsPage), null, tag);
                break;
            case "glance":
                NavigateRoot(typeof(StatsPage), null, "stats");
                break;
            case "lastfm":
                NavigateRoot(typeof(LastFmPage), null, tag);
                break;
            case "up-next":
                ShowQueue();
                break;
            case "profile":
                ShowProfileMenu();
                break;
            case "video-home":
                NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.Home), tag);
                break;
            case "video-subscriptions":
                NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.Subscriptions), tag);
                break;
            case "video-explore":
                NavigateRoot(typeof(VideoExplorePage), null, tag);
                break;
            case "video-channels":
                NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.Channels), tag);
                break;
            case "video-later":
                NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.WatchLater), tag);
                break;
            case "video-liked":
                NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.Liked), tag);
                break;
            case "video-history":
                NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.History), tag);
                break;
            case "new-playlist":
                _ = Dialogs.CreatePlaylistAsync([]);
                break;
            case not null when tag.StartsWith("playlist:", StringComparison.Ordinal)
                                && Guid.TryParse(tag["playlist:".Length..], out var id):
                NavigateRoot(typeof(UserPlaylistPage), id, tag);
                break;
        }
    }

    /// <summary>Search results is a place only once there is a search; the sidebar gains it then.</summary>
    public void SearchFor(string query)
    {
        query = query.Trim();
        SearchResultsItem.Visibility = Visibility.Visible;
        TitleSearch.Text = query;
        if (ContentFrame.Content is SearchPage open)
        {
            if (query.Length > 0)
            {
                open.Search(query);
            }

            SelectTag("search");
            open.FocusSearch();
        }
        else
        {
            NavigateRoot(typeof(SearchPage), query.Length > 0 ? query : null, "search");
            DispatcherQueue.TryEnqueue(() => (ContentFrame.Content as SearchPage)?.FocusSearch());
        }
    }

    private void ShowSearch()
    {
        var query = TitleSearch.Text.Trim();
        if (query.Length > 0)
        {
            SearchFor(query);
            return;
        }

        SearchResultsItem.Visibility = Visibility.Visible;
        if (ContentFrame.Content is SearchPage open)
        {
            SelectTag("search");
            open.FocusSearch();
            return;
        }

        NavigateRoot(typeof(SearchPage), null, "search");
        DispatcherQueue.TryEnqueue(() => (ContentFrame.Content as SearchPage)?.FocusSearch());
    }

    /// <summary>Search submitted from the Search page's own centered pill: a pasted link
    /// plays or opens what it points at, anything else searches.</summary>
    public void SubmitSearch(string query)
    {
        query = query.Trim();
        if (query.Length == 0)
        {
            return;
        }

        if (YouTubeLink.Parse(query) is { } link)
        {
            OpenLink(link);
            return;
        }

        SearchFor(query);
    }

    private void OnBackClick(object sender, RoutedEventArgs e) => GoBack();

    private void GoBack()
    {
        if (_nowPlayingOpen)
        {
            CloseNowPlaying();
            return;
        }

        if (ContentFrame.CanGoBack)
        {
            ContentFrame.GoBack();
        }
    }

    private void UpdateBackButton()
    {
        var canGoBack = ContentFrame.CanGoBack;
        BackButton.IsEnabled = canGoBack;
        ContentBack.Visibility = canGoBack ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnContentNavigated(object sender, Microsoft.UI.Xaml.Navigation.NavigationEventArgs args)
    {
        RefreshCapsuleGlass();
        UpdateBackButton();
        // Now Playing and the watch page are whole players: the bars step aside while they're open.
        UpdateVideoBar();
        TitleSearch.PlaceholderText = args.Content is IVideoPage ? "Search YouTube" : "Songs, albums, artists or a link";
        if (args.SourcePageType == typeof(SearchPage))
        {
            SearchResultsItem.Visibility = Visibility.Visible;
        }

        // The pane shows the section the page belongs to; detail pages keep their section lit.
        _currentTag = TagFor(args.SourcePageType, args.Parameter);
        if (_currentTag is null)
        {
            return;
        }

        if (_currentTag == "settings")
        {
            Nav.SelectedItem = Nav.SettingsItem;
        }
        else
        {
            SelectTag(_currentTag);
        }
    }

    private static string? TagFor(Type page, object? parameter) => page.Name switch
    {
        nameof(HomePage) => "home",
        nameof(BrowsePage) or nameof(MoodPage) => "browse",
        nameof(SearchPage) => "search",
        nameof(HistoryPage) => "history",
        nameof(StatsPage) => "stats",
        nameof(LastFmPage) => "lastfm",
        nameof(SongsPage) => (parameter as string) switch
        {
            "recent" => "recent",
            "downloads" => "downloads",
            "offline" => "offline",
            _ => "liked",
        },
        nameof(LibraryGridPage) => (parameter as string) switch
        {
            "playlists" => "playlists",
            "artists" => "artists",
            _ => "albums",
        },
        nameof(UserPlaylistPage) => parameter is Guid id ? $"playlist:{id}" : null,
        nameof(AlbumPage) => "albums",
        nameof(PlaylistPage) => "playlists",
        nameof(ArtistPage) => "artists",
        nameof(SettingsPage) => "settings",
        nameof(VideoExplorePage) => "video-explore",
        nameof(VideoListPage) => (parameter as VideoListRequest)?.Kind switch
        {
            VideoListKind.Subscriptions => "video-subscriptions",
            VideoListKind.Channels => "video-channels",
            VideoListKind.WatchLater => "video-later",
            VideoListKind.Liked => "video-liked",
            VideoListKind.History => "video-history",
            _ => "video-home",
        },
        _ => null,
    };

    private void SelectTag(string tag)
    {
        if (tag == "settings")
        {
            Nav.SelectedItem = Nav.SettingsItem;
            return;
        }

        // Playlists opened from the grid or a song menu keep the Playlists section lit;
        // every video destination (its tabs included) keeps the one Videos item lit.
        var match = tag.StartsWith("playlist:", StringComparison.Ordinal) ? "playlists"
            : tag.StartsWith("video-", StringComparison.Ordinal) ? "video-home"
            : tag;
        var item = Nav.MenuItems.Concat(Nav.FooterMenuItems)
            .OfType<NavigationViewItem>()
            .FirstOrDefault(i => i.Tag as string == match);
        if (item is not null)
        {
            Nav.SelectedItem = item;
        }
    }

    // MARK: sidebar counts and foot

    private void RefreshSidebar()
    {
        SetBadge(LikedItem, App.Library.Liked.Length);
        SetBadge(DownloadsItem, App.AudioStore.Downloads.Length);
    }

    private static void SetBadge(NavigationViewItem item, int count)
    {
        if (count <= 0)
        {
            item.InfoBadge = null;
        }
        else if (item.InfoBadge is InfoBadge badge)
        {
            badge.Value = count;
        }
        else
        {
            item.InfoBadge = new InfoBadge { Value = count };
        }
    }

    private void ShowQueue() => ShowNowPlaying("queue");

    // MARK: Now Playing overlay

    /// <summary>Whether the full-window Now Playing overlay is open.</summary>
    public bool IsNowPlayingOpen => _nowPlayingOpen;

    /// <summary>Opens Now Playing as a full-window overlay over the title bar, sidebar and
    /// floating capsule; <c>"queue"</c> or <c>"lyrics"</c> picks the side panel.</summary>
    public void ShowNowPlaying(object? parameter = null)
    {
        if (Playback.CurrentSong is null)
        {
            return;
        }

        if (_nowPlayingOpen && NowPlayingFrame.Content is NowPlayingPage current)
        {
            current.ShowPanel(parameter);
            return;
        }

        if (NowPlayingFrame.Content is NowPlayingPage stale)
        {
            stale.Unhook();
        }

        NowPlayingFrame.Content = null;
        NowPlayingFrame.BackStack.Clear();
        _nowPlayingOpen = true;
        NowPlayingHost.Opacity = 0;
        NowPlayingHost.Visibility = Visibility.Visible;
        NowPlayingFrame.Navigate(typeof(NowPlayingPage), parameter, new SuppressNavigationTransitionInfo());
        UpdateVideoBar();

        var fade = new Storyboard();
        var animation = new DoubleAnimation
        {
            To = 1,
            Duration = TimeSpan.FromMilliseconds(260),
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        };
        Storyboard.SetTarget(animation, NowPlayingHost);
        Storyboard.SetTargetProperty(animation, "Opacity");
        fade.Children.Add(animation);
        fade.Begin();
    }

    /// <summary>Closes the Now Playing overlay and returns to the shell.</summary>
    public void CloseNowPlaying()
    {
        if (!_nowPlayingOpen)
        {
            return;
        }

        _nowPlayingOpen = false;
        if (NowPlayingFrame.Content is NowPlayingPage open)
        {
            open.Unhook();
        }

        UpdateVideoBar();
        var fade = new Storyboard();
        var animation = new DoubleAnimation
        {
            To = 0,
            Duration = TimeSpan.FromMilliseconds(160),
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseIn },
        };
        Storyboard.SetTarget(animation, NowPlayingHost);
        Storyboard.SetTargetProperty(animation, "Opacity");
        fade.Children.Add(animation);
        fade.Completed += (_, _) =>
        {
            if (_nowPlayingOpen)
            {
                return;
            }

            NowPlayingHost.Visibility = Visibility.Collapsed;
            NowPlayingFrame.Content = null;
            NowPlayingFrame.BackStack.Clear();
        };
        fade.Begin();
    }

    // MARK: search in the title bar

    private void OnSearchTextChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        if (args.Reason != AutoSuggestionBoxTextChangeReason.UserInput)
        {
            return;
        }

        _suggestTimer?.Stop();
        _linkSuggestion = YouTubeLink.Parse(sender.Text);
        if (sender.Text.Trim().Length == 0)
        {
            sender.ItemsSource = App.Library.Searches.Take(8).ToList();
            return;
        }

        // A pasted YouTube link is offered instead of searching for the URL itself.
        if (_linkSuggestion is { } link)
        {
            _suggestCancel?.Cancel();
            sender.ItemsSource = new[] { link.OpenTitle };
            sender.IsSuggestionListOpen = true;
            return;
        }

        _suggestTimer?.Start();
    }

    private async System.Threading.Tasks.Task LoadSuggestionsAsync(string text)
    {
        // The link row is the only suggestion for a link, even if a tick was already queued.
        if (YouTubeLink.Parse(text) is not null)
        {
            return;
        }

        _suggestCancel?.Cancel();
        var cancel = _suggestCancel = new CancellationTokenSource();
        try
        {
            var suggestions = await EngineHost.Music.SuggestionsAsync(text.Trim(), cancel.Token);
            if (!cancel.IsCancellationRequested && TitleSearch.Text == text)
            {
                TitleSearch.ItemsSource = suggestions.Take(8).ToList();
            }
        }
        catch (Exception)
        {
            // Suggestions are a nicety; the search itself still works.
        }
    }

    private void OnSearchSubmitted(AutoSuggestBox sender, AutoSuggestBoxQuerySubmittedEventArgs args)
    {
        var chosen = args.ChosenSuggestion as string;
        var query = (chosen ?? args.QueryText).Trim();
        var link = chosen is not null && _linkSuggestion is { } pending && chosen == pending.OpenTitle
            ? pending
            : YouTubeLink.Parse(args.QueryText);
        _suggestTimer?.Stop();
        _suggestCancel?.Cancel();
        sender.ItemsSource = null;

        // A pasted YouTube or YouTube Music link plays (or opens) what it points at.
        if (link is not null)
        {
            _linkSuggestion = null;
            sender.Text = "";
            OpenLink(link);
            return;
        }

        if (query.Length == 0)
        {
            return;
        }

        sender.Text = query;

        // While a video page is open the search is YouTube's.
        if (ContentFrame.Content is IVideoPage)
        {
            if (ContentFrame.Content is VideoListPage open && open.IsSearch)
            {
                open.Search(query);
            }
            else
            {
                NavigateTo(typeof(VideoListPage), new VideoListRequest(VideoListKind.Search, query));
            }

            return;
        }

        SearchFor(query);
    }

    /// <summary>A link from search: a song plays with its radio, anything else opens its page.</summary>
    private void OpenLink(YouTubeLink link)
    {
        switch (link)
        {
            case YouTubeLink.Song song when ContentFrame.Content is IVideoPage:
                OpenVideo(new FluentMusic.Core.Video.Video(song.VideoId, "YouTube video"));
                break;
            case YouTubeLink.Song song:
                _ = Playback.PlayLinkedSongAsync(song.VideoId);
                break;
            case YouTubeLink.Album album:
                NavigateTo(typeof(AlbumPage), album.BrowseId);
                break;
            case YouTubeLink.Playlist playlist:
                NavigateTo(typeof(PlaylistPage), playlist.Id);
                break;
            case YouTubeLink.Artist artist:
                NavigateTo(typeof(ArtistPage), artist.ChannelId);
                break;
        }
    }

    public void SetSearchText(string query)
    {
        TitleSearch.Text = query;
        (ContentFrame.Content as SearchPage)?.SetSearchText(query);
    }

    private void AddShortcuts()
    {
        void Add(VirtualKey key, VirtualKeyModifiers modifiers, Action action)
        {
            var accelerator = new KeyboardAccelerator { Key = key, Modifiers = modifiers };
            accelerator.Invoked += (_, args) =>
            {
                action();
                args.Handled = true;
            };
            Root.KeyboardAccelerators.Add(accelerator);
        }

        Add(VirtualKey.F, VirtualKeyModifiers.Control, ShowSearch);
        Add(VirtualKey.P, VirtualKeyModifiers.Control | VirtualKeyModifiers.Shift, () => _ = FluentMusic.Services.Profiles.SwitchBackAsync());
        Add(VirtualKey.Left, VirtualKeyModifiers.Menu, GoBack);
        Add(VirtualKey.GoBack, VirtualKeyModifiers.None, GoBack);
        Add(VirtualKey.Right, VirtualKeyModifiers.Control, SkipNextTrack);
        Add(VirtualKey.Left, VirtualKeyModifiers.Control, SkipPreviousTrack);
        Add(VirtualKey.Left, VirtualKeyModifiers.Control | VirtualKeyModifiers.Menu, () =>
        {
            if (VideoIsMedia)
            {
                Video.Skip(-App.Settings.SkipSeconds);
            }
            else
            {
                Playback.Skip(-App.Settings.SkipSeconds);
            }
        });
        Add(VirtualKey.Right, VirtualKeyModifiers.Control | VirtualKeyModifiers.Menu, () =>
        {
            if (VideoIsMedia)
            {
                Video.Skip(App.Settings.SkipSeconds);
            }
            else
            {
                Playback.Skip(App.Settings.SkipSeconds);
            }
        });
        Root.KeyboardAcceleratorPlacementMode = KeyboardAcceleratorPlacementMode.Hidden;

        // Space plays/pauses unless something that types or presses has focus.
        Root.AddHandler(UIElement.KeyDownEvent, new KeyEventHandler((_, args) =>
        {
            if (args.Key != VirtualKey.Space)
            {
                return;
            }

            var focused = FocusManager.GetFocusedElement(Root.XamlRoot);
            if (focused is TextBox or AutoSuggestBox or ButtonBase or ListViewItem or Slider or ToggleSwitch)
            {
                return;
            }

            TogglePlayback();
            args.Handled = true;
        }), true);

        // Now Playing's own keys while the player is open, then the watch page's. Unless
        // something that types has focus; arrows stay with a focused slider, which they move.
        Root.AddHandler(UIElement.KeyDownEvent, new KeyEventHandler((_, args) =>
        {
            var focused = FocusManager.GetFocusedElement(Root.XamlRoot);
            if (_nowPlayingOpen && NowPlayingFrame.Content is NowPlayingPage player)
            {
                if (focused is TextBox or AutoSuggestBox)
                {
                    return;
                }

                if (args.Key == VirtualKey.Escape)
                {
                    if (player.HandleEscape())
                    {
                        args.Handled = true;
                    }

                    return;
                }

                if (args.Key == VirtualKey.Space)
                {
                    return;
                }

                if (focused is Slider && args.Key is VirtualKey.Left or VirtualKey.Right or VirtualKey.Up or VirtualKey.Down)
                {
                    return;
                }

                var modifiers = InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Control).HasFlag(CoreVirtualKeyStates.Down)
                    || InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Menu).HasFlag(CoreVirtualKeyStates.Down);
                if (!modifiers && player.HandleKey(args.Key))
                {
                    if (args.Key == VirtualKey.M)
                    {
                        SyncMuteGlyph();
                    }

                    args.Handled = true;
                }

                return;
            }

            if (ContentFrame.Content is not VideoWatchPage page || args.Key == VirtualKey.Space)
            {
                return;
            }

            if (focused is TextBox or AutoSuggestBox
                || (focused is Slider && args.Key is VirtualKey.Left or VirtualKey.Right or VirtualKey.Up or VirtualKey.Down))
            {
                return;
            }

            var keys = InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Control).HasFlag(CoreVirtualKeyStates.Down)
                || InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Menu).HasFlag(CoreVirtualKeyStates.Down);
            if (!keys && page.HandleKey(args.Key))
            {
                args.Handled = true;
            }
        }), true);

        Root.AddHandler(UIElement.KeyDownEvent, new KeyEventHandler(OnZoomKeyDown), true);
    }

    // MARK: zoom

    /// <summary>Ctrl + and Ctrl - step the content's scale; Ctrl 0 puts it back to 100%.
    /// The main row's + and - arrive as the OEM keys, which the accelerator list cannot
    /// name, so the keys are read here instead.</summary>
    private void OnZoomKeyDown(object sender, KeyRoutedEventArgs args)
    {
        if (!InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Control).HasFlag(CoreVirtualKeyStates.Down)
            || InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Menu).HasFlag(CoreVirtualKeyStates.Down))
        {
            return;
        }

        switch ((int)args.Key)
        {
            case 0xBB: // =
            case 0x6B: // the numeric keypad's +
                ZoomBy(1);
                args.Handled = true;
                break;

            case 0xBD: // -
            case 0x6D: // the numeric keypad's -
                ZoomBy(-1);
                args.Handled = true;
                break;

            case 0x30: // 0
                SetZoom(1);
                args.Handled = true;
                break;
        }
    }

    /// <summary>Puts the saved zoom back before the first layout; the window keeps its size,
    /// and the content inside is what changes.</summary>
    private void RestoreZoom()
    {
        var saved = App.Settings.UiZoom;
        _zoom = double.IsFinite(saved) && saved > 0
            ? Math.Clamp(saved, ZoomSteps[0], ZoomSteps[^1])
            : 1;
    }

    private void ZoomBy(int direction)
    {
        var index = NearestZoomIndex(_zoom);
        SetZoom(ZoomSteps[Math.Clamp(index + direction, 0, ZoomSteps.Length - 1)]);
    }

    private static int NearestZoomIndex(double zoom)
    {
        var index = 0;
        for (var i = 1; i < ZoomSteps.Length; i++)
        {
            if (Math.Abs(ZoomSteps[i] - zoom) < Math.Abs(ZoomSteps[index] - zoom))
            {
                index = i;
            }
        }

        return index;
    }

    private void SetZoom(double zoom)
    {
        var wanted = Math.Clamp(zoom, ZoomSteps[0], ZoomSteps[^1]);
        if (Math.Abs(wanted - _zoom) > 0.0001)
        {
            _zoom = wanted;
            App.Settings.Update(settings => settings.UiZoom = _zoom);
            ApplyZoom();
        }

        ZoomBadgeText.Text = $"{Math.Round(_zoom * 100)}%";
        ZoomBadge.Visibility = Visibility.Visible;
        _zoomTimer?.Stop();
        _zoomTimer?.Start();
    }

    /// <summary>The content lays out at the room divided by the zoom, then is scaled back up:
    /// text grows and less fits, as a browser zoom does. The title bar keeps Windows' caption
    /// buttons but scales its own content with the zoom, down to a usable floor.</summary>
    private void ApplyZoom()
    {
        var width = ZoomHost.ActualWidth;
        var height = ZoomHost.ActualHeight;
        if (width > 0 && height > 0)
        {
            ZoomContent.Width = width / _zoom;
            ZoomContent.Height = height / _zoom;
            ZoomScale.ScaleX = _zoom;
            ZoomScale.ScaleY = _zoom;
        }

        ApplyTitleBarScale();
        UpdateSidebarWidths();
    }

    /// <summary>The title bar content is laid out at the room divided by its scale, then
    /// scaled back up, the same way the page content is. Windows' caption buttons keep
    /// their native size, so the bar itself stays at the standard height.</summary>
    private void ApplyTitleBarScale()
    {
        _titleScale = Math.Clamp(_zoom, TitleBarMinScale, 1);
        var width = AppTitleBar.ActualWidth;
        var height = AppTitleBar.ActualHeight;
        if (width <= 0 || height <= 0)
        {
            return;
        }

        var layoutWidth = width / _titleScale;
        var layoutHeight = height / _titleScale;
        if (!double.IsFinite(TitleBarContent.Width) || Math.Abs(TitleBarContent.Width - layoutWidth) > 0.5)
        {
            TitleBarContent.Width = layoutWidth;
        }

        if (!double.IsFinite(TitleBarContent.Height) || Math.Abs(TitleBarContent.Height - layoutHeight) > 0.5)
        {
            TitleBarContent.Height = layoutHeight;
        }

        TitleBarScale.ScaleX = _titleScale;
        TitleBarScale.ScaleY = _titleScale;
        UpdateTitleBarRegions();
    }

    // MARK: player bar

    private void OnTrackChanged()
    {
        var song = Playback.CurrentSong;
        if (VideoSession.SongId is not null && VideoSession.SongId != song?.Id)
        {
            StopSessionVideo(resumeMusic: false);
        }

        TrackTitleText.Text = song?.Title ?? "Nothing playing";
        TrackArtistText.Text = song?.ArtistLine ?? "";
        Art.SetSource(CoverImage, song?.Artwork);
        CoverGlyph.Visibility = song?.Artwork is null ? Visibility.Visible : Visibility.Collapsed;
        LikeButton.Visibility = song is null ? Visibility.Collapsed : Visibility.Visible;
        UpdateLike();

        NextButton.IsEnabled = Playback.CanNext;
        PreviousButton.IsEnabled = song is not null;
        QueueButton.IsEnabled = MiniButton.IsEnabled = ShuffleButton.IsEnabled = RepeatButton.IsEnabled = song is not null;
        _smtc.SetTransport(Playback.CanPrev, Playback.CanNext);
        VideoBadge.Visibility = song?.IsVideo == true ? Visibility.Visible : Visibility.Collapsed;
        UpdateTitleBadgeLayout();
        if (!VideoIsMedia)
        {
            Scrubber.Maximum = Math.Max(1, Playback.DurationSeconds);
            Scrubber.Value = Math.Clamp(Playback.PositionSeconds, 0, Scrubber.Maximum);
            BarProgress.Maximum = Scrubber.Maximum;
            BarProgress.Value = Scrubber.Value;
            ElapsedText.Text = song is null ? "" : FormatTime(Scrubber.Value);
            TotalText.Text = Playback.DurationSeconds > 0 ? FormatTime(Playback.DurationSeconds) : "";
        }

        OnQueueModesChanged();
        UpdateUpNext();
        UpdateTaskbar();
        UpdateVideoBar();

        // One toast per song, and only when the track really changed: TrackChanged also
        // fires when the queue modes or the known duration change.
        if (song is null)
        {
            _notifiedSongId = null;
        }
        else if (song.Id != _notifiedSongId)
        {
            _notifiedSongId = song.Id;
            Notifications.SongChanged(song, Playback.IsPlaying);
        }
    }

    private void OnQueueModesChanged()
    {
        ShuffleButton.IsChecked = Playback.Queue.IsShuffled;
        var repeat = Playback.Queue.Repeat;
        RepeatButton.IsChecked = repeat != RepeatMode.Off;
        RepeatIcon.Glyph = repeat == RepeatMode.One ? "" : "";
        ToolTipService.SetToolTip(RepeatButton, repeat switch
        {
            RepeatMode.All => "Repeat all",
            RepeatMode.One => "Repeat one",
            _ => "Repeat off",
        });
        NextButton.IsEnabled = Playback.CanNext;
        UpdateUpNext();
    }

    private void UpdateUpNext()
    {
        if (UpNextBar is null)
        {
            return;
        }

        var next = Playback.NextSong;
        var show = next is not null && PlayerBar.Visibility == Visibility.Visible;
        UpNextBar.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
        if (!show || next is null)
        {
            return;
        }

        UpNextTitle.Text = next.Title;
        UpNextArtist.Text = next.ArtistLine;
        Art.SetSource(UpNextCover, next.Artwork);
    }

    private void OnUpNextTapped(object sender, TappedRoutedEventArgs e)
    {
        if (Playback.NextSong is not null)
        {
            _ = Playback.NextAsync();
        }
    }

    private void OnShuffleClick(object sender, RoutedEventArgs e) => Playback.SetShuffle(ShuffleButton.IsChecked == true);

    private void OnRepeatClick(object sender, RoutedEventArgs e) => Playback.CycleRepeat();

    private void OnQueueClick(object sender, RoutedEventArgs e)
    {
        if (_nowPlayingOpen)
        {
            if (NowPlayingFrame.Content is NowPlayingPage open)
            {
                open.ShowPanel("queue");
            }
        }
        else if (Playback.CurrentSong is not null)
        {
            ShowNowPlaying("queue");
        }
    }

    private void OnLyricsClick(object sender, RoutedEventArgs e)
    {
        if (_nowPlayingOpen)
        {
            if (NowPlayingFrame.Content is NowPlayingPage open)
            {
                open.ShowPanel("lyrics");
            }
        }
        else if (Playback.CurrentSong is not null)
        {
            ShowNowPlaying("lyrics");
        }
    }

    private void UpdateLike()
    {
        var liked = Playback.CurrentSong is { } song && App.Library.IsLiked(song);
        LikeIcon.Glyph = liked ? "" : "";
        LikeIcon.Foreground = liked
            ? (Brush)Application.Current.Resources["AccentTextFillColorPrimaryBrush"]
            : (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"];
        var label = liked ? "Remove from Liked" : "Add to Liked";
        ToolTipService.SetToolTip(LikeButton, label);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(LikeButton, label);
    }

    private void OnLikeClick(object sender, RoutedEventArgs e)
    {
        if (Playback.CurrentSong is { } song)
        {
            App.Library.ToggleLike(song);
        }
    }

    /// <summary>The cover or title opens Now Playing over the shell.</summary>
    private void OnNowPlayingTapped(object sender, TappedRoutedEventArgs e) => ShowNowPlaying();

    private void OnArtistTapped(object sender, TappedRoutedEventArgs e)
    {
        e.Handled = true;
        if (Playback.CurrentSong?.Artists.FirstOrDefault(a => a.Id is not null) is { Id: { } id })
        {
            NavigateTo(typeof(ArtistPage), id);
        }
    }

    private void OnPlayStateChanged()
    {
        var video = VideoIsMedia;
        var playing = video ? Video.IsPlaying : Playback.IsPlaying;
        var loading = video ? Video.IsLoading || Video.IsBuffering : Playback.IsLoading;
        PlayPauseIcon.Glyph = playing ? "" : "";
        PlayPauseIcon.Visibility = loading ? Visibility.Collapsed : Visibility.Visible;
        BarLoading.IsActive = loading;
        BarLoading.Visibility = loading ? Visibility.Visible : Visibility.Collapsed;
        var label = playing ? "Pause (Space)" : "Play (Space)";
        ToolTipService.SetToolTip(PlayPauseButton, label);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(PlayPauseButton, playing ? "Pause" : "Play");
        PlayPauseButton.IsEnabled = Playback.CurrentSong is not null;
        Scrubber.IsEnabled = Playback.CurrentSong is not null;
        NextButton.IsEnabled = Playback.CanNext;
        BarVisualizer?.SetActive(playing);
        SyncMuteGlyph();
        UpdateTaskbar();
    }

    private void OnPositionTick()
    {
        // The like state is read again each tick too: a cheap belt to the Changed braces.
        if (LikeButton.Visibility == Visibility.Visible) UpdateLike();
        UpdateTaskbar();
        if (VideoIsMedia)
        {
            // The music bar follows the video's own clock while its song plays.
            UpdateVideoBarTime();
            return;
        }

        var duration = Playback.DurationSeconds;
        if (duration <= 0 || _scrubbing)
        {
            return;
        }

        DrawMusicBarTime(Playback.PositionSeconds, duration);
    }

    /// <summary>Draws the music bar's scrubber, progress line and times from a position and duration.</summary>
    private void DrawMusicBarTime(double position, double duration)
    {
        if (duration > 0)
        {
            Scrubber.Maximum = duration;
            Scrubber.Value = Math.Clamp(position, 0, duration);
        }

        BarProgress.Maximum = Math.Max(1, duration);
        BarProgress.Value = Math.Clamp(position, 0, BarProgress.Maximum);
        ElapsedText.Text = FormatTime(Math.Max(0, position));
        TotalText.Text = duration > 0 ? FormatTime(duration) : "";
    }

    /// <summary>The taskbar's transport buttons and progress bar follow the queue, or the song's video.</summary>
    private void UpdateTaskbar()
    {
        if (VideoIsMedia)
        {
            _taskbar?.Update(
                Playback.CurrentSong is not null,
                Video.IsPlaying,
                Video.IsLoading || Video.IsBuffering,
                Video.Position,
                Video.Duration);
            return;
        }

        _taskbar?.Update(
            Playback.CurrentSong is not null,
            Playback.IsPlaying,
            Playback.IsLoading,
            Playback.PositionSeconds,
            Playback.DurationSeconds);
    }

    private static string FormatTime(double seconds)
    {
        var total = (long)Math.Round(Math.Max(0, seconds));
        var hours = total / 3600;
        var minutes = total % 3600 / 60;
        var secs = total % 60;
        return hours > 0 ? $"{hours}:{minutes:D2}:{secs:D2}" : $"{minutes}:{secs:D2}";
    }

    private void OnPlayPauseClick(object sender, RoutedEventArgs e) => TogglePlayback();

    private void OnMiniClick(object sender, RoutedEventArgs e) => ShowMiniPlayer();

    private void OnPrevClick(object sender, RoutedEventArgs e) => SkipPreviousTrack();

    private void OnNextClick(object sender, RoutedEventArgs e) => SkipNextTrack();

    private void OnMuteClick(object sender, RoutedEventArgs e)
    {
        if (VideoIsMedia)
        {
            Video.IsMuted = !Video.IsMuted;
        }
        else
        {
            Playback.SetMuted(!Playback.IsMuted);
        }

        SyncMuteGlyph();
    }

    private void SyncMuteGlyph()
    {
        var muted = VideoIsMedia ? Video.IsMuted : Playback.IsMuted;
        MuteIcon.Glyph = muted ? "\uE74F" : "\uE767";
        ToolTipService.SetToolTip(MuteButton, muted ? "Unmute" : "Mute");
    }

    private void OnOutputClick(object sender, RoutedEventArgs e) => AudioOutputMenu.Show(OutputButton);

    private void OnVolumeChanged(object sender, Microsoft.UI.Xaml.Controls.Primitives.RangeBaseValueChangedEventArgs e)
    {
        Playback.SetVolumePercent(e.NewValue);
        Video.SetVolume(e.NewValue);
        if (_suppressVolumePersistence)
        {
            return;
        }

        _volumeSaveTimer?.Stop();
        _volumeSaveTimer?.Start();
    }

    /// <summary>Follows volume changes made in Now Playing, the stage or the floating card.</summary>
    private void SyncVolumeFromSettings()
    {
        var volume = App.Volume;
        if (Math.Abs(VolumeSlider.Value - volume) < 0.01)
        {
            return;
        }

        _volumeSaveTimer?.Stop();
        _suppressVolumePersistence = true;
        try
        {
            VolumeSlider.Value = volume;
        }
        finally
        {
            _suppressVolumePersistence = false;
        }
    }

    /// <summary>Puts the listener's chosen icon on each surface: the window and taskbar,
    /// the tray, the title bar logo and the mini player if it is open. Only what changed is
    /// touched, so saving any other setting never reloads an icon.</summary>
    public void ApplyIconSettings()
    {
        if (TitleBarIcon is null)
        {
            return;
        }

        var settings = App.Settings;
        var window = AppIcons.Resolve(settings.AppIconWindow);
        if (!string.Equals(_appliedWindowIcon, window.Id, StringComparison.Ordinal))
        {
            var hadWindowIcon = _appliedWindowIcon is not null;
            _appliedWindowIcon = window.Id;
            AppWindow.SetIcon(window.IcoPath);
            AppIdentity.RefreshIcon(window.PngPath);
            if (hadWindowIcon)
            {
                JumpList.Apply(window.IcoPath);
            }
        }

        var tray = AppIcons.Resolve(settings.AppIconTray);
        if (!string.Equals(_appliedTrayIcon, tray.Id, StringComparison.Ordinal))
        {
            _appliedTrayIcon = tray.Id;
            _tray?.SetIcon(tray.IcoPath);
        }

        var title = AppIcons.Resolve(settings.AppIconTitleBar);
        if (!string.Equals(_appliedTitleIcon, title.Id, StringComparison.Ordinal))
        {
            _appliedTitleIcon = title.Id;
            TitleBarIcon.Source = new BitmapImage(new Uri(title.PngUri));
        }

        _mini?.ApplyIcon();
    }

    /// <summary>Puts the active theme's Glass Lab values on the capsule's liquid-glass brush
    /// and matches the capsule's shape to the chosen corner radius. Safe to call before the
    /// capsule is loaded; the Loaded handler applies them again once it is.</summary>
    public void ApplyCapsuleGlassSettings()
    {
        if (Capsule is null || CapsuleGlassLayer is null)
        {
            return;
        }

        var light = CapsuleGlassLayer.ActualTheme switch
        {
            ElementTheme.Light => true,
            ElementTheme.Dark => false,
            _ => (Content as FrameworkElement)?.ActualTheme == ElementTheme.Light,
        };
        var glass = light ? App.Settings.GlassLight : App.Settings.GlassDark;
        glass.Normalize();

        var radius = glass.CornerRadius;
        Capsule.CornerRadius = new CornerRadius(radius);
        CapsuleGlassLayer.RadiusX = radius;
        CapsuleGlassLayer.RadiusY = radius;

        if (CapsuleGlassLayer.Fill is WinUI.Composition.Hlsl.LiquidGlassBrush brush)
        {
            ApplyGlassValues(brush, glass, radius);
        }

        if (UpNextCapsule is not null && UpNextGlassLayer is not null)
        {
            var upRadius = Math.Min(radius, 16);
            UpNextCapsule.CornerRadius = new CornerRadius(upRadius);
            UpNextGlassLayer.RadiusX = upRadius;
            UpNextGlassLayer.RadiusY = upRadius;
            if (UpNextGlassLayer.Fill is WinUI.Composition.Hlsl.LiquidGlassBrush upBrush)
            {
                ApplyGlassValues(upBrush, glass, upRadius);
            }
        }

        SyncCapsuleGlassScale();
    }

    /// <summary>Copies the Glass Lab values onto a liquid-glass brush; the core radius
    /// stays the one the layer is drawn with.</summary>
    private static void ApplyGlassValues(WinUI.Composition.Hlsl.LiquidGlassBrush brush, FluentMusic.Core.GlassSettings glass, double radius)
    {
        brush.CornerRadius = radius;
        brush.BlurRadius = glass.BlurRadius;
        brush.RefractionStrength = glass.RefractionStrength;
        brush.DispersionStrength = glass.DispersionStrength;
        brush.BezelWidth = glass.BezelWidth;
        brush.GlassThickness = glass.GlassThickness;
        brush.RefractiveIndex = glass.RefractiveIndex;
        brush.HighlightStrength = glass.HighlightStrength;
        brush.HighlightSharpness = glass.HighlightSharpness;
        brush.SpecularWidth = glass.SpecularWidth;
        brush.InnerShadowStrength = glass.InnerShadowStrength;
        brush.TintRed = glass.TintRed;
        brush.TintGreen = glass.TintGreen;
        brush.TintBlue = glass.TintBlue;
        brush.TintOpacity = glass.TintOpacity;
        brush.Saturation = glass.Saturation;
        brush.RefFresnelRange = glass.RefFresnelRange;
        brush.RefFresnelFactor = glass.RefFresnelFactor;
        brush.RefFresnelHardness = glass.RefFresnelHardness;
    }

    /// <summary>The HLSL liquid-glass shader maps logical pixels using the display scale;
    /// re-read it after load, DPI changes and theme-resource brush swaps.</summary>
    private void SyncCapsuleGlassScale()
    {
        var scale = Capsule.XamlRoot?.RasterizationScale ?? 1;
        foreach (var layer in new[] { CapsuleGlassLayer, UpNextGlassLayer })
        {
            if (layer?.Fill is WinUI.Composition.Hlsl.LiquidGlassBrush brush &&
                Math.Abs(brush.RasterizationScale - scale) > 0.001)
            {
                brush.RasterizationScale = scale;
            }
        }
    }

    /// <summary>A page change behind the capsule doesn't invalidate the composition backdrop
    /// on its own: the glass would keep showing the previous page until something scrolled.
    /// Re-applying the brush makes the compositor capture the new page straight away.</summary>
    private void RefreshCapsuleGlass()
    {
        foreach (var layer in new[] { CapsuleGlassLayer, UpNextGlassLayer })
        {
            if (layer?.Fill is WinUI.Composition.Hlsl.LiquidGlassBrush brush)
            {
                brush.IsEnabled = false;
                brush.IsEnabled = true;
            }
        }

        SyncCapsuleGlassScale();
    }

    private void OnPlayerBarSizeChanged(object sender, SizeChangedEventArgs e)
    {
        // The capsule is centered in the content area: 520-760px wide, tighter only when
        // the window itself leaves less room.
        Capsule.Width = Math.Clamp(e.NewSize.Width - 56, 520, 760);
        if (UpNextCapsule is not null)
        {
            // The mini pill sits directly above the left end of the centred capsule.
            var left = Math.Max(0, (e.NewSize.Width - Capsule.Width) / 2);
            UpNextCapsule.Margin = new Thickness(left, 0, 0, 0);
        }
        // Under 700 the utility row would crowd the volume, so the slider hides and mute stays.
        VolumeSlider.Visibility = e.NewSize.Width < 700 ? Visibility.Collapsed : Visibility.Visible;
        SyncCapsuleGlassScale();
    }

    private void OnTrackTextSizeChanged(object sender, SizeChangedEventArgs e) => UpdateTitleBadgeLayout();

    /// <summary>Keeps the video and like badges inline right after the title: the title takes
    /// what the text cell leaves once the visible badges have their room, then trims.</summary>
    private void UpdateTitleBadgeLayout()
    {
        if (TrackTitleText is null || TrackTextCell is null)
        {
            return;
        }

        var available = TrackTextCell.ActualWidth;
        if (available <= 0)
        {
            return;
        }

        var reserved = 0.0;
        if (VideoBadge.Visibility == Visibility.Visible)
        {
            var width = VideoBadge.DesiredSize.Width;
            if (width <= 0)
            {
                VideoBadge.Measure(new Windows.Foundation.Size(double.PositiveInfinity, double.PositiveInfinity));
                width = VideoBadge.DesiredSize.Width;
            }

            reserved += (width > 0 ? width : 34) + 4;
        }

        if (LikeButton.Visibility == Visibility.Visible)
        {
            reserved += LikeButton.Width + 4;
        }

        TrackTitleText.MaxWidth = Math.Max(0, available - reserved);
    }

    // MARK: profiles

    /// <summary>Only with a choice to make: one profile, and nothing about profiles shows here.</summary>
    private void UpdateProfileItem()
    {
        var roster = FluentMusic.Services.Profiles.Roster;
        var active = roster.Active;
        ProfileItem.Visibility = roster.HasSeveral ? Visibility.Visible : Visibility.Collapsed;
        ProfileName.Text = active.DisplayName;
        ProfileDetail.Text = active.Subtitle;
        var label = $"{active.DisplayName}, {active.Subtitle}. Switch profile";
        ToolTipService.SetToolTip(ProfileItem, label);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(ProfileItem, label);
    }

    private void ShowProfileMenu()
    {
        var roster = FluentMusic.Services.Profiles.Roster;
        var menu = new MenuFlyout();
        foreach (var profile in roster.Profiles)
        {
            var item = new RadioMenuFlyoutItem
            {
                Text = profile.DisplayName,
                GroupName = "Profile",
                IsChecked = profile.Id == roster.ActiveId,
            };
            item.Click += (_, _) => _ = FluentMusic.Services.Profiles.SwitchAsync(profile.Id);
            menu.Items.Add(item);
        }

        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(SongMenu.Item("Manage profiles…", "\uE713", () => _ = ProfilesDialog.ShowAsync()));
        menu.ShowAt(ProfileItem);
    }

    // MARK: video

    /// <summary>Starts a video and opens its page; the one everything that opens a video goes through.</summary>
    public void OpenVideo(FluentMusic.Core.Video.Video video)
    {
        _ = Video.PlayAsync(video);
        if (ContentFrame.Content is not VideoWatchPage)
        {
            NavigateTo(typeof(VideoWatchPage));
        }
    }

    /// <summary>Convert to Video: plays the clip in Now Playing's cover area, over the song,
    /// so the listener never has to leave the player for the Videos tab.</summary>
    public void ShowVideoForCurrentSong(FluentMusic.Core.Video.Video video)
    {
        if (Playback.CurrentSong is null)
        {
            return;
        }

        if (!_nowPlayingOpen)
        {
            ShowNowPlaying();
        }

        if (NowPlayingFrame.Content is NowPlayingPage page)
        {
            page.ShowVideo(video);
        }
    }

    /// <summary>Videos is one clean sidebar item; its extra destinations are reached from the Videos page itself.</summary>
    private void UpdateVideoSidebar()
    {
        var on = App.Settings.ShowsVideos;
        VideoHomeItem.Visibility = on ? Visibility.Visible : Visibility.Collapsed;
        VideosHeader.Visibility = VideoSubscriptionsItem.Visibility = VideoExploreItem.Visibility =
            VideoChannelsItem.Visibility = VideoLaterItem.Visibility = VideoLikedItem.Visibility =
            VideoHistoryItem.Visibility = Visibility.Collapsed;

        // Turned off: nothing of it stays behind, not a video in the bar nor a page of it.
        if (!on)
        {
            if (Video.HasVideo)
            {
                Video.Stop();
            }

            if (ContentFrame.Content is IVideoPage)
            {
                NavigateRoot(typeof(HomePage), null, "home");
            }
        }
    }

    /// <summary>One bar at a time: the music's, the video's while a video is on, none on a
    /// whole-window player. The picture follows to the bar when the watch page is left.</summary>
    private void UpdateVideoBar()
    {
        var onWatch = ContentFrame.Content is VideoWatchPage;
        var session = VideoIsMedia;
        var videoOn = Video.HasVideo && !onWatch && !session;
        PlayerBar.Visibility = !onWatch && !_nowPlayingOpen && !videoOn ? Visibility.Visible : Visibility.Collapsed;
        UpdateUpNext();
        VideoBar.Visibility = videoOn && !_nowPlayingOpen ? Visibility.Visible : Visibility.Collapsed;
        if (VideoBar.Visibility == Visibility.Visible)
        {
            if (!Video.IsAttached(VideoBarPicture))
            {
                Video.Attach(VideoBarPicture);
            }

            VideoBarTitle.Text = Video.Current?.Title ?? "";
            VideoBarChannel.Text = Video.Current?.Channel?.Name ?? "";
            VideoPlayIcon.Glyph = Video.IsPlaying ? "\uF8AE" : "\uF5B0";
            var label = Video.IsPlaying ? "Pause" : "Play";
            ToolTipService.SetToolTip(VideoPlayButton, $"{label} (Space)");
            Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(VideoPlayButton, label);
            UpdateVideoBarTime();
        }
        else if (session)
        {
            OnPlayStateChanged();
            UpdateVideoBarTime();
        }
    }

    private void UpdateVideoBarTime()
    {
        if (VideoIsMedia)
        {
            if (PlayerBar.Visibility == Visibility.Visible && !_scrubbing)
            {
                DrawMusicBarTime(Video.Position, Video.Duration);
            }

            return;
        }

        if (VideoBar.Visibility != Visibility.Visible || _videoScrubbing)
        {
            return;
        }

        var duration = Video.Duration;
        if (duration > 0)
        {
            VideoScrubber.Maximum = duration;
            VideoScrubber.Value = Math.Clamp(Video.Position, 0, duration);
        }

        VideoElapsed.Text = FormatTime(Video.Position);
        VideoTotal.Text = FormatTime(duration);
    }

    private void OnVideoBarTapped(object sender, TappedRoutedEventArgs e)
    {
        if (Video.HasVideo)
        {
            NavigateTo(typeof(VideoWatchPage));
        }
    }

    private void OnVideoPlayClick(object sender, RoutedEventArgs e) => Video.TogglePlay();

    private void OnVideoBackClick(object sender, RoutedEventArgs e) => Video.Skip(-10);

    private void OnVideoAheadClick(object sender, RoutedEventArgs e) => Video.Skip(10);

    private void OnVideoCloseClick(object sender, RoutedEventArgs e)
    {
        Video.Detach(VideoBarPicture);
        Video.Stop();
    }

    // MARK: sidebar video control

    /// <summary>A small player in the sidebar while a YouTube video is on: it mirrors the
    /// picture's title, thumbnail and transport, and follows the pane opening.</summary>
    private void UpdateSidebarVideo()
    {
        if (SidebarVideoCard is null)
        {
            return;
        }

        var show = Video.HasVideo && Nav.IsPaneOpen && Nav.IsPaneVisible;
        SidebarVideoCard.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
        if (!show || Video.Current is not { } video)
        {
            return;
        }

        if (_sidebarVideoId != video.Id)
        {
            _sidebarVideoId = video.Id;
            SidebarVideoThumb.Source = new BitmapImage(video.Thumbnail?.Url ?? video.ThumbnailUrl);
            SidebarVideoTitle.Text = video.Title;
            SidebarVideoSubtitle.Text = video.Channel?.Name ?? "";
            ToolTipService.SetToolTip(SidebarVideoTitle, video.Title);
        }

        var playing = Video.IsPlaying;
        SidebarVideoPlayIcon.Glyph = playing ? "\uF8AE" : "\uF5B0";
        var label = playing ? "Pause video (Space)" : "Play video (Space)";
        ToolTipService.SetToolTip(SidebarVideoPlay, label);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(SidebarVideoPlay, playing ? "Pause video" : "Play video");
    }

    private void OnSidebarVideoPlayClick(object sender, RoutedEventArgs e) => Video.TogglePlay();

    private void OnSidebarVideoCloseClick(object sender, RoutedEventArgs e)
    {
        if (VideoIsMedia)
        {
            VideoSession.Stop(resumeMusic: true);
        }
        else
        {
            Video.Stop();
        }
    }

    private void OnSidebarVideoTapped(object sender, TappedRoutedEventArgs e)
    {
        if (VideoIsMedia)
        {
            ShowNowPlaying();
        }
        else if (Video.HasVideo)
        {
            NavigateTo(typeof(VideoWatchPage));
        }
    }

    /// <summary>The watch page filling the screen: no title bar, sidebar or bar around it.</summary>
    public void SetVideoFullScreen(bool on)
    {
        if (_videoFullScreen == on)
        {
            return;
        }

        _videoFullScreen = on;
        AppWindow.SetPresenter(on ? AppWindowPresenterKind.FullScreen : AppWindowPresenterKind.Overlapped);
        AppTitleBar.Visibility = on ? Visibility.Collapsed : Visibility.Visible;
        Root.RowDefinitions[0].Height = new GridLength(on ? 0 : TitleBarHeight);
        Nav.IsPaneVisible = !on;
    }

    // MARK: status ribbon

    private void OnStatusRaised(PlaybackService.StatusTone tone, string message)
    {
        StatusRibbon.Message = message;
        StatusRibbon.Title = string.Empty;
        StatusRibbon.Severity = tone == PlaybackService.StatusTone.Pacing ? InfoBarSeverity.Informational : InfoBarSeverity.Error;
        StatusRibbon.IsOpen = true;
        _statusTimer?.Stop();
        _statusTimer?.Start();

        // A failure while the window is away deserves a toast; pacing notes do not.
        if (tone == PlaybackService.StatusTone.Fault)
        {
            Notifications.Fault(message);
        }
    }

    private void OnStatusClosed(InfoBar sender, object args) => _statusTimer?.Stop();

    /// <summary>A short note in the ribbon, for pages (import done, saved, and the like).</summary>
    public void Note(string message) => OnStatusRaised(PlaybackService.StatusTone.Pacing, message);

    // MARK: updates

    /// <summary>Shows the updater's notice in the shell while a newer build is waiting.
    /// Closing it hides it for this version; Settings keeps the full card.</summary>
    private void RefreshUpdateRibbon()
    {
        if (UpdateRibbon is null)
        {
            return;
        }

        var updates = App.Updates;
        if (updates.Latest is not { } release)
        {
            UpdateRibbon.IsOpen = false;
            return;
        }

        var visible = updates.State is (UpdateState.Available or UpdateState.Checking
                or UpdateState.Downloading or UpdateState.Ready or UpdateState.Installing)
            && _dismissedUpdate != release.Version.ToString();
        if (!visible)
        {
            UpdateRibbon.IsOpen = false;
            return;
        }

        var state = updates.State;
        UpdateRibbon.Title = state switch
        {
            UpdateState.Downloading => "Downloading update",
            UpdateState.Ready => "Update ready",
            UpdateState.Installing => "Installing update",
            _ => "Update available",
        };
        UpdateRibbon.Message = state switch
        {
            UpdateState.Downloading => $"FluentMusic {release.Version} · {updates.Progress:P0}",
            UpdateState.Ready => $"FluentMusic {release.Version} is ready to install.",
            UpdateState.Installing => $"FluentMusic {release.Version} is being installed.",
            _ => $"FluentMusic {release.Version} is available.",
        };
        UpdateRibbonButton.Content = state switch
        {
            UpdateState.Ready => "Install",
            UpdateState.Downloading => "Downloading…",
            UpdateState.Installing => "Installing…",
            _ => "Update",
        };
        UpdateRibbonButton.IsEnabled = state is UpdateState.Available or UpdateState.Ready;
        UpdateRibbon.IsOpen = true;
    }

    private void OnUpdateRibbonClosed(InfoBar sender, object args) =>
        _dismissedUpdate = App.Updates.Latest?.Version.ToString();

    private async void OnUpdateRibbonActionClick(object sender, RoutedEventArgs e)
    {
        var updates = App.Updates;
        if (updates.State == UpdateState.Ready)
        {
            await ConfirmInstallUpdateAsync();
            return;
        }

        if (updates.State != UpdateState.Available)
        {
            return;
        }

        UpdateRibbonButton.IsEnabled = false;
        var release = updates.Latest;
        var downloaded = await updates.DownloadAsync();
        RefreshUpdateRibbon();
        if (downloaded && release is not null && _dismissedUpdate != release.Version.ToString())
        {
            await ConfirmInstallUpdateAsync();
        }
    }

    private async Task ConfirmInstallUpdateAsync()
    {
        if (App.Updates.Latest is not { } release || App.Updates.State != UpdateState.Ready)
        {
            return;
        }

        var dialog = new ContentDialog
        {
            XamlRoot = Root.XamlRoot,
            Title = "Install and restart?",
            Content = $"FluentMusic {release.Version} will replace this copy of FluentMusic and reopen in a moment.",
            PrimaryButtonText = "Install and restart",
            CloseButtonText = "Later",
            DefaultButton = ContentDialogButton.Primary,
        };
        if (await dialog.ShowAsync() == ContentDialogResult.Primary)
        {
            App.Updates.InstallAndRestart();
            RefreshUpdateRibbon();
        }
    }

    // MARK: SMTC + tray

    private void OnSmtcButton(SystemMediaTransportControlsButton button)
    {
        switch (button)
        {
            case SystemMediaTransportControlsButton.Play:
            case SystemMediaTransportControlsButton.Pause:
                TogglePlayback();
                break;
            case SystemMediaTransportControlsButton.Next:
                SkipNextTrack();
                break;
            case SystemMediaTransportControlsButton.Previous:
                SkipPreviousTrack();
                break;
        }
    }

    private void OnTrayCommand(uint command)
    {
        switch (command)
        {
            case TrayIconHost.MenuPlayPause:
                TogglePlayback();
                break;
            case TrayIconHost.MenuShow:
                ShowFromTray();
                break;
            case TrayIconHost.MenuExit:
                ExitApplication();
                break;
        }
    }

    /// <summary>
    /// Brings the running window forward: from the tray, or because a second
    /// launch was redirected here. Restores a minimised/hidden window first.
    /// </summary>
    public void ShowFromTray()
    {
        var hwnd = WinRT.Interop.WindowNative.GetWindowHandle(this);
        AppWindow.Show();
        Win32.ShowWindowAsync(hwnd, Win32.SW_RESTORE);
        Activate();
        if (!Win32.SetForegroundWindow(hwnd) || Win32.GetForegroundWindow() != hwnd)
        {
            Win32.SwitchToThisWindow(hwnd, altTab: true);
        }
    }

    /// <summary>
    /// Open the compact overlay, or bring the one that is already open forward. It is a
    /// second window so the library stays usable behind it; a second request focuses the
    /// same overlay instead of stacking another.
    /// </summary>
    /// <summary>Whether the listener can see what is playing: the window is up and not minimized,
    /// or the mini player is open. A song notification is for when they cannot.</summary>
    public bool ShowsPlayback =>
        _mini is not null ||
        (AppWindow.IsVisible && (AppWindow.Presenter as OverlappedPresenter)?.State != OverlappedPresenterState.Minimized);

    public void ShowMiniPlayer()
    {
        if (Playback.CurrentSong is null)
        {
            return;
        }

        if (_mini is not null)
        {
            _mini.Activate();
            return;
        }

        var mini = new MiniPlayerWindow();
        _mini = mini;
        mini.Closed += (_, _) =>
        {
            if (ReferenceEquals(_mini, mini))
            {
                _mini = null;
            }
        };
        mini.Activate();
    }

    /// <summary>Hiding the library hides the overlay with it; there is nothing left to see.</summary>
    public void CloseMiniPlayer()
    {
        var mini = _mini;
        _mini = null;
        mini?.Close();
    }

    private void ExitApplication()
    {
        try
        {
            WindowPlacement.Save(Handle);
            Shutdown();
        }
        catch (Exception error)
        {
            App.WriteError("exiting FluentMusic", error);
        }
        finally
        {
            Environment.Exit(0);
        }
    }

    /// <summary>Hands the shell integrations back once, whether the listener chose Exit
    /// or closed the window with close-to-tray off. The guard keeps the Closed handler
    /// from disposing the engine a second time after ExitApplication already did.</summary>
    private void Shutdown()
    {
        if (_shutdown)
        {
            return;
        }

        _shutdown = true;
        CloseMiniPlayer();
        Video.Flush();
        Playback.Shutdown();
        _taskbar?.Dispose();
        _tray?.Dispose();
        _smtc.Dispose();
        App.ForgetShell(this);
        _current = null;
    }

    /// <summary>The end of a Windows session: keep the queue, the library and the
    /// window placement, but do not stop playback in case the shutdown is cancelled.</summary>
    private static void FlushSession()
    {
        if (_current is { } window)
        {
            WindowPlacement.Save(window.Handle);
        }

        PlaybackService.Instance.SaveState();
        App.Library.Flush();
        App.AudioStore.Flush();
        App.Settings.Save();
    }

    private static nint OnWndProc(nint hwnd, uint msg, nint wParam, nint lParam)
    {
        switch (msg)
        {
            case Win32.WM_GETMINMAXINFO:
            {
                var scale = Win32.GetDpiForWindow(hwnd) / 96.0;
                var info = Marshal.PtrToStructure<Win32.MINMAXINFO>(lParam);
                info.ptMinTrackSize.X = (int)Math.Ceiling(MinWindowDipWidth * scale);
                info.ptMinTrackSize.Y = (int)Math.Ceiling(MinWindowDipHeight * scale);
                Marshal.StructureToPtr(info, lParam, false);
                return 0;
            }

            case Win32.WM_CLOSE:
                if (_current is not null)
                {
                    WindowPlacement.Save(hwnd);
                }

                if (App.CloseToTray && _current is not null)
                {
                    _current.CloseMiniPlayer();
                    _current.AppWindow.Hide();
                    return 0;
                }

                break;

            case Win32.WM_EXITSIZEMOVE:
                if (_current is not null)
                {
                    WindowPlacement.Save(hwnd);
                }

                break;

            case Win32.WM_COMMAND:
            {
                var id = (int)((long)wParam & 0xFFFF);
                var code = (int)(((long)wParam >> 16) & 0xFFFF);
                if (code == Taskbar.ThumbnailClicked && _current?._taskbar?.HandleCommand(id) == true)
                {
                    return 0;
                }

                break;
            }

            case Win32.WM_QUERYENDSESSION:
                FlushSession();
                return 1;

            case Win32.WM_ENDSESSION:
                if (wParam != 0)
                {
                    FlushSession();
                }

                return 0;

            case TrayIconHost.TrayCallbackMessage:
                _current?._tray?.HandleMessage(lParam);
                return 0;

            case Win32.WM_NCDESTROY:
                if (_current is not null && _current._previousWndProc != 0)
                {
                    Win32.SetWindowLongPtr(hwnd, Win32.GWLP_WNDPROC, _current._previousWndProc);
                    _current._previousWndProc = 0;
                }

                break;
        }

        if (_current is not null && _current._previousWndProc != 0)
        {
            return Win32.CallWindowProc(_current._previousWndProc, hwnd, msg, wParam, lParam);
        }

        return 0;
    }
}
