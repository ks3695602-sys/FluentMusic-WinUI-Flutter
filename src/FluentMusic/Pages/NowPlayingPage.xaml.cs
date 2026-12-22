using System;
using System.Collections.ObjectModel;
using System.Linq;
using FluentMusic.Core;
using FluentMusic.Core.Video;
using FluentMusic.Helpers;
using FluentMusic.Playback;
using FluentMusic.Services;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Navigation;
using VirtualKey = Windows.System.VirtualKey;

namespace FluentMusic.Pages;

/// <summary>
/// Now Playing, ported from the Mac's NowPlayingView and restyled after the FluentMusic
/// mobile player: the cover blurred into an ambient background, large artwork (easing
/// back while paused), metadata, scrubber, transport and a glass volume pill on the left;
/// lyrics open by default as a cinematic pane on the right, or the queue panel when asked
/// for; both take the cover's place when narrow. Always dark, as on the Mac. Esc, Close
/// or the player bar's cover close it.
/// </summary>
public sealed partial class NowPlayingPage : Page
{
    /// <summary>Whether the queue panel was open, kept for the session as the Mac keeps its panel.</summary>
    private static bool _queueOpen;

    /// <summary>Whether the lyrics panel was open, kept for the session. Lyrics open by default.</summary>
    private static bool _lyricsOpen = true;

    /// <summary>Where a side panel is installed: the layout's column, the narrow host,
    /// or beside the picture in the theater / full-screen video stage.</summary>
    private enum PanelPlace
    {
        Layout,
        Narrow,
        Stage,
    }

    private PanelPlace _queuePlace = PanelPlace.Layout;
    private PanelPlace _lyricsPlace = PanelPlace.Layout;

    private PlaybackService Playback => PlaybackService.Instance;
    private readonly ObservableCollection<QueueItem> _upcoming = [];
    private string? _paletteFor;
    private string? _backdropFor;
    private System.Threading.CancellationTokenSource? _backdropCancel;
    private bool _driftStarted;
    private bool _driftPaused;
    private bool _wide = true;
    private bool _scrubbing;
    private bool _dragging;
    private QueueItem? _dragged;
    private int _dragFrom;
    private Song[]? _cleared;
    private readonly DispatcherTimer _undoTimer = new() { Interval = TimeSpan.FromSeconds(6) };
    private ScrollViewer? _queueScroller;
    private bool _unhooked;

    // MARK: lyrics

    /// <summary>The panel that shows the words and follows the song.</summary>
    private LyricsPanel? _lyrics;

    private string? _lyricsFor;

    // MARK: the music video

    /// <summary>The one video player, shared with the Videos tab and the video bar.</summary>
    private static readonly VideoPlaybackService VideoPlayer = VideoPlaybackService.Instance;

    private static readonly double[] VideoSpeeds = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];

    /// <summary>Whether the picture (not just the sound) of that video is showing.</summary>
    private bool _videoMode;

    /// <summary>The theater / full-screen stage over the player, and whether it fills the screen.</summary>
    private bool _stage;
    private bool _fullScreen;

    /// <summary>Whether the window is wide enough for lyrics beside the stage picture.</summary>
    private bool _stageRoom;

    private bool _stageScrubbing;
    private bool _settingsOpen;
    private bool _syncingVolume;
    private int _settingsGeneration;

    private readonly DispatcherTimer _stageHideTimer = new() { Interval = TimeSpan.FromSeconds(3) };

    private string? _videoSearchingFor;

    public NowPlayingPage()
    {
        InitializeComponent();
        UpNext.ItemsSource = _upcoming;
        UpNext.ContextRequested += OnUpNextContext;

        Scrubbing.Attach(Scrubber, on => _scrubbing = on, seconds =>
        {
            if (VideoIsMedia)
            {
                VideoPlayer.Seek(seconds);
            }
            else
            {
                Playback.SeekSeconds(seconds);
            }
        });
        Scrubber.ValueChanged += (_, _) =>
        {
            if (_scrubbing) UpdateTimes(Scrubber.Value);
        };
        Scrubbing.Attach(StageScrubber, on => _stageScrubbing = on, VideoPlayer.Seek, () => VideoPlayer.HasVideo);
        StageScrubber.ValueChanged += (_, _) =>
        {
            if (_stageScrubbing) UpdateStageTimes(StageScrubber.Value);
        };

        _stageHideTimer.Tick += (_, _) => HideStageControls();

        _undoTimer.Tick += (_, _) =>
        {
            _undoTimer.Stop();
            _cleared = null;
            RenderQueueHeader();
        };

        // The lyrics: the panel follows the song, and the listener's own scrolling
        // takes over from it when they scroll away.
        _lyrics = new LyricsPanel(LyricsScroll, LyricsLines, DispatcherQueue);
        _lyrics.Seek = seconds =>
        {
            if (VideoIsMedia)
            {
                VideoPlayer.Seek(seconds);
            }
            else
            {
                Playback.SeekSeconds(seconds);
            }
        };
        _lyrics.Share = (lines, index) =>
        {
            if (Playback.CurrentSong is { } song) _ = LyricsShare.ShowAsync(song, lines, index);
        };
        // The panel asks the player where the song is, every frame: the app's own
        // tick only comes twice a second, and a word that fills in half-second steps
        // reads as a sequence of keyframes rather than a word being sung.
        _lyrics.PositionSource = () => VideoIsMedia ? VideoPlayer.Position : Playback.PositionSeconds;
        LyricsScroll.PointerPressed += (_, _) => _lyrics.UserScrolled = true;
        LyricsScroll.PointerWheelChanged += (_, _) => _lyrics.UserScrolled = true;
    }

    protected override void OnNavigatedTo(NavigationEventArgs args)
    {
        base.OnNavigatedTo(args);
        _unhooked = false;
        if (args.Parameter is "queue")
        {
            // The queue button opens the queue directly; the two side panels share one
            // column, so asking for the queue also puts the lyrics away.
            _queueOpen = true;
            _lyricsOpen = false;
        }
        else if (args.Parameter is "lyrics")
        {
            _lyricsOpen = true;
            _queueOpen = false;
        }
        else if (_lyricsOpen)
        {
            _queueOpen = false;
        }

        Playback.TrackChanged += OnTrackChanged;
        Playback.QueueChanged += OnQueueChanged;
        Playback.PlayStateChanged += OnPlayStateChanged;
        Playback.PositionTick += OnPositionTick;
        Playback.SleepChanged += OnSleepChanged;
        App.Library.Changed += OnLibraryChanged;
        EnergySaver.Changed += OnEnergySaverChanged;
        VideoPlayer.Changed += OnVideoChanged;
        VideoPlayer.Tick += OnVideoTick;
        VideoPlayer.Ended += OnVideoEnded;
        var previousVolume = _syncingVolume;
        _syncingVolume = true;
        try
        {
            Volume.Value = App.Volume;
            StageVolume.Value = App.Volume;
        }
        finally
        {
            _syncingVolume = previousVolume;
        }

        VideoPlayer.SetVolume(App.Volume);
        UpdateSleepPill();
        RenderTrack();
        RenderQueue();
        RenderPlayState();
        ApplyLayout();
        // A video keeps playing when the overlay closes: reopen on its picture.
        SetVideoPicture(VideoIsMedia);
        if (_lyricsOpen)
        {
            // The panel was left open when the page was closed: it starts following again.
            _lyrics?.PlayEntrance();
        }
    }

    protected override void OnNavigatedFrom(NavigationEventArgs args)
    {
        base.OnNavigatedFrom(args);
        Unhook();
    }

    /// <summary>Stops following the player and releases the panel timers once, whether
    /// the overlay closes through the shell or the page is navigated away.</summary>
    public void Unhook()
    {
        if (_unhooked)
        {
            return;
        }

        _unhooked = true;
        Playback.TrackChanged -= OnTrackChanged;
        Playback.QueueChanged -= OnQueueChanged;
        Playback.PlayStateChanged -= OnPlayStateChanged;
        Playback.PositionTick -= OnPositionTick;
        Playback.SleepChanged -= OnSleepChanged;
        App.Library.Changed -= OnLibraryChanged;
        EnergySaver.Changed -= OnEnergySaverChanged;
        VideoPlayer.Changed -= OnVideoChanged;
        VideoPlayer.Tick -= OnVideoTick;
        VideoPlayer.Ended -= OnVideoEnded;
        // The video bar draws the picture once the overlay is gone.
        _stageHideTimer.Stop();
        if (_stage)
        {
            _stage = false;
            _fullScreen = false;
            App.Shell?.SetVideoFullScreen(false);
            VideoStage.Visibility = Visibility.Collapsed;
            VideoPlayer.Detach(StageSurface);
        }

        VideoPlayer.Detach(VideoSurface);
        _videoMode = false;
        _undoTimer.Stop();
        _lyrics?.Pause();
        _lyrics?.Dispose();
        Drift.Stop();
        _driftStarted = false;
        _driftPaused = false;
        _backdropCancel?.Cancel();
        _backdropCancel?.Dispose();
        _backdropCancel = null;
    }

    /// <summary>Switches the side panel while the overlay is already open: the capsule's
    /// Lyrics/Queue buttons ask for one directly.</summary>
    public void ShowPanel(object? parameter)
    {
        switch (parameter)
        {
            case "queue":
                _queueOpen = true;
                _lyricsOpen = false;
                RenderQueue();
                ApplyLayout();
                break;
            case "lyrics":
                _lyricsOpen = true;
                _queueOpen = false;
                ApplyLayout();
                _lyrics?.PlayEntrance();
                _lyrics?.SetPosition(MediaPosition);
                _lyrics?.Follow();
                break;
        }
    }

    /// <summary>The time the words follow: the video while its song is playing, else the song.</summary>
    private double MediaPosition => VideoIsMedia ? VideoPlayer.Position : Playback.PositionSeconds;

    private void OnTrackChanged() => DispatcherQueue.TryEnqueue(RenderTrack);
    private void OnQueueChanged() => DispatcherQueue.TryEnqueue(RenderQueue);
    private void OnPlayStateChanged() => DispatcherQueue.TryEnqueue(RenderPlayState);
    private void OnLibraryChanged() => DispatcherQueue.TryEnqueue(UpdateLike);
    private void OnSleepChanged() => DispatcherQueue.TryEnqueue(UpdateSleepPill);
    private void OnEnergySaverChanged() => DispatcherQueue.TryEnqueue(RenderPlayState);

    // MARK: the song

    private void RenderTrack()
    {
        var song = Playback.CurrentSong;
        Idle.Visibility = song is null ? Visibility.Visible : Visibility.Collapsed;
        Layout.Visibility = song is null ? Visibility.Collapsed : Visibility.Visible;
        if (song is null)
        {
            return;
        }

        TitleText.Text = song.Title;
        ArtistText.Text = song.ArtistLine;
        ArtistLink.IsEnabled = song.Artists.Any(a => a.Id is not null);
        FitMetadata();
        Art.SetSource(Cover, song.Artwork);
        Art.SetSource(CompactCoverImage, song.Artwork);
        // A video belongs to the song it was found for: a new song puts the artwork back.
        VideoSession.Prune();
        if (VideoSession.SongId is not null && VideoSession.SongId != song.Id)
        {
            StopVideo();
        }

        FailureBanner.Visibility = Visibility.Collapsed;
        UpdateLike();
        OnPositionTick();
        _ = ShowBackdropAsync(song);
        _ = PaintAsync(song);
        _ = LoadLyricsAsync(song);
    }

    /// <summary>Heavy, smooth Gaussian blur of the cover behind the player.</summary>
    private async System.Threading.Tasks.Task ShowBackdropAsync(Song song)
    {
        if (_backdropFor == song.Id && BackdropArt.Source is not null)
        {
            return;
        }

        _backdropCancel?.Cancel();
        _backdropCancel?.Dispose();
        var cancel = _backdropCancel = new System.Threading.CancellationTokenSource();
        _backdropFor = song.Id;

        var source = await ArtBlur.BlurredAsync(song.Artwork, cancel.Token);
        if (cancel.IsCancellationRequested || _backdropFor != song.Id)
        {
            return;
        }

        if (source is null)
        {
            BackdropArt.Source = null;
            return;
        }

        BackdropArt.Opacity = 0;
        BackdropArt.Source = source;
        Fade(BackdropArt, 1);
    }

    // MARK: lyrics

    /// <summary>
    /// The lyrics for this song, from the services that answer best. They are asked for
    /// when the song starts (the panel is not the only thing that wants them), so the
    /// words are usually already there by the time the panel opens.
    /// </summary>
    private async System.Threading.Tasks.Task LoadLyricsAsync(Song song)
    {
        if (_lyricsFor == song.Id)
        {
            return;
        }

        _lyricsFor = song.Id;
        LyricsEmpty.Visibility = Visibility.Collapsed;
        LyricsOffsetBar.Visibility = Visibility.Collapsed;
        _lyrics?.Load(null);

        Lyrics? lyrics;
        try
        {
            lyrics = await LyricsService.For(song);
        }
        catch (Exception)
        {
            lyrics = null;
        }

        if (_lyricsFor != song.Id)
        {
            return; // another song took over while the services were answering
        }

        _lyrics?.Load(lyrics);
        var offset = App.Library.LyricsOffset(song.Id);
        _lyrics?.Offset = offset;
        LyricsOffsetText.Text = FormatLyricsOffset(offset);
        LyricsOffsetBar.Visibility = lyrics is { IsSynced: true } ? Visibility.Visible : Visibility.Collapsed;
        if (lyrics is null)
        {
            LyricsEmpty.Visibility = Visibility.Visible;
            return;
        }

        _lyrics?.PlayEntrance();
    }

    private const double LyricsOffsetStep = 0.5;

    private void OnLyricsOffsetEarlierClick(object sender, RoutedEventArgs e) =>
        ShiftLyricsOffset(-LyricsOffsetStep);

    private void OnLyricsOffsetLaterClick(object sender, RoutedEventArgs e) =>
        ShiftLyricsOffset(LyricsOffsetStep);

    private void OnLyricsOffsetResetClick(object sender, RoutedEventArgs e) => SetLyricsOffset(0);

    private void ShiftLyricsOffset(double delta) => SetLyricsOffset((_lyrics?.Offset ?? 0) + delta);

    /// <summary>The correction is kept per song by the Library, so it follows the listener to
    /// the mini player and the next session. Positive holds the words back; negative brings
    /// them forward.</summary>
    private void SetLyricsOffset(double offset)
    {
        var rounded = Math.Round(Math.Clamp(offset, -30, 30) * 10, MidpointRounding.AwayFromZero) / 10;
        if (_lyrics is not null) _lyrics.Offset = rounded;
        if (Playback.CurrentSong is { } song) App.Library.SetLyricsOffset(rounded, song.Id);
        LyricsOffsetText.Text = FormatLyricsOffset(rounded);
        _lyrics?.SetPosition(MediaPosition);
        _lyrics?.Follow();
    }

    private static string FormatLyricsOffset(double offset)
    {
        if (Math.Abs(offset) < 0.05) return "0.0s";
        var sign = offset > 0 ? "+" : "\u2212";
        return sign + Math.Abs(offset).ToString("0.0", System.Globalization.CultureInfo.InvariantCulture) + "s";
    }
    /// <summary>The background takes the cover's three strongest colours.</summary>
    private async System.Threading.Tasks.Task PaintAsync(Song song)
    {
        if (_paletteFor == song.Id) return;
        _paletteFor = song.Id;
        // The last song's tint goes at once; the blurred cover carries the page meanwhile.
        Fade(BlobA, 0);
        Fade(BlobB, 0);
        Fade(BlobC, 0);
        if (await ArtAccent.PaletteAsync(song.Artwork) is not { Length: >= 2 } palette || _paletteFor != song.Id)
        {
            return;
        }

        BlobAColor.Color = palette[0];
        BlobAFade.Color = Windows.UI.Color.FromArgb(0, palette[0].R, palette[0].G, palette[0].B);
        BlobBColor.Color = palette[1];
        BlobBFade.Color = Windows.UI.Color.FromArgb(0, palette[1].R, palette[1].G, palette[1].B);
        var third = palette.Length >= 3 ? palette[2] : palette[0];
        BlobCColor.Color = third;
        BlobCFade.Color = Windows.UI.Color.FromArgb(0, third.R, third.G, third.B);
        Fade(BlobA, 0.58);
        Fade(BlobB, 0.48);
        Fade(BlobC, 0.40);
    }

    /// <summary>A plain storyboard fade. [scar] An OpacityTransition on these drifting
    /// rectangles fails the whole page's XAML load (XamlParseException at InitializeComponent).</summary>
    private static void Fade(UIElement element, double to)
    {
        var animation = new Microsoft.UI.Xaml.Media.Animation.DoubleAnimation
        {
            To = to,
            Duration = TimeSpan.FromMilliseconds(800),
        };
        Microsoft.UI.Xaml.Media.Animation.Storyboard.SetTarget(animation, element);
        Microsoft.UI.Xaml.Media.Animation.Storyboard.SetTargetProperty(animation, "Opacity");
        var story = new Microsoft.UI.Xaml.Media.Animation.Storyboard();
        story.Children.Add(animation);
        story.Begin();
    }

    private void UpdateLike()
    {
        var liked = Playback.CurrentSong is { } song && App.Library.IsLiked(song);
        LikeIcon.Glyph = liked ? "" : "";
        LikeIcon.Foreground = new SolidColorBrush(liked ? Windows.UI.Color.FromArgb(255, 0xFF, 0x4F, 0x8B) : Colors.White);
        var label = liked ? "Remove from Liked" : "Add to Liked";
        ToolTipService.SetToolTip(LikeButton, label);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(LikeButton, label);
    }

    private void RenderPlayState()
    {
        var video = VideoIsMedia;
        var playing = video ? VideoPlayer.IsPlaying : Playback.IsPlaying;
        var loading = video ? VideoPlayer.IsLoading || VideoPlayer.IsBuffering : Playback.IsLoading;
        PlayIcon.Glyph = playing ? "" : "";
        PlayIcon.Visibility = loading ? Visibility.Collapsed : Visibility.Visible;
        LoadingRing.IsActive = loading;
        LoadingRing.Visibility = loading ? Visibility.Visible : Visibility.Collapsed;
        ToolTipService.SetToolTip(PlayButton, playing ? "Pause (Space)" : "Play (Space)");
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(PlayButton, playing ? "Pause" : "Play");

        // The cover sits full size while sound plays, a little back while paused or loading.
        // The video is not the cover: it is left alone.
        if (!_videoMode)
        {
            (playing && !loading ? CoverIn : CoverOut).Begin();
        }

        ToolTipService.SetToolTip(VideoToggle, _videoMode
            ? "Show song artwork"
            : video ? "Show music video" : "Play music video");
        // The live mesh drifts behind the player, unless the listener turned that off,
        // the system has animations turned off, or Windows Energy Saver is on.
        var animate = new Windows.UI.ViewManagement.UISettings().AnimationsEnabled &&
            FluentMusic.Core.Settings.Current.AnimatesPlayerBackground &&
            !EnergySaver.IsOn;
        UpdateDrift(playing, animate);
        SyncVideoOverlay();
        if (_stage)
        {
            SyncStage();
        }
    }

    /// <summary>
    /// Runs the live mesh while music plays. A pause holds the mesh exactly where it is
    /// and resuming carries on from there, instead of restarting the drift from zero.
    /// </summary>
    private void UpdateDrift(bool playing, bool animate)
    {
        if (playing && animate)
        {
            if (!_driftStarted)
            {
                Drift.Begin();
                _driftStarted = true;
                _driftPaused = false;
            }
            else if (_driftPaused)
            {
                Drift.Resume();
                _driftPaused = false;
            }
        }
        else if (_driftStarted && !_driftPaused)
        {
            Drift.Pause();
            _driftPaused = true;
        }
    }

    private void OnPositionTick()
    {
        if (VideoIsMedia)
        {
            // The video's own tick draws the scrubber while its sound is playing.
            return;
        }

        var duration = Playback.DurationSeconds;
        if (_scrubbing || duration <= 0)
        {
            return;
        }

        Scrubber.Maximum = duration;
        Scrubber.Value = Math.Clamp(Playback.PositionSeconds, 0, duration);
        UpdateTimes(Scrubber.Value);
        _lyrics?.SetPosition(Playback.PositionSeconds);
        _lyrics?.Follow();
    }

    private void UpdateTimes(double position)
    {
        var duration = VideoIsMedia ? VideoPlayer.Duration : Playback.DurationSeconds;
        ElapsedText.Text = Format(position);
        RemainingText.Text = "-" + Format(Math.Max(0, duration - position));
    }

    private static string Format(double seconds)
    {
        var total = (long)Math.Floor(Math.Max(0, seconds));
        return total >= 3600 ? $"{total / 3600}:{total % 3600 / 60:D2}:{total % 60:D2}" : $"{total / 60}:{total % 60:D2}";
    }

    // MARK: the queue

    private void RenderQueue()
    {
        ShuffleToggle.IsChecked = TransportShuffleToggle.IsChecked = Playback.Queue.IsShuffled;
        var repeat = Playback.Queue.Repeat;
        RepeatToggle.IsChecked = TransportRepeatToggle.IsChecked = repeat != RepeatMode.Off;
        RepeatIcon.Glyph = TransportRepeatIcon.Glyph = repeat == RepeatMode.One ? "" : "";
        RepeatText.Text = repeat == RepeatMode.One ? "Repeat one" : "Repeat";
        ToolTipService.SetToolTip(TransportRepeatToggle, repeat switch
        {
            RepeatMode.All => "Repeat all",
            RepeatMode.One => "Repeat one",
            _ => "Repeat off",
        });
        AutoplayToggle.IsChecked = Playback.Autoplay;

        if (!_dragging)
        {
            var upcoming = Playback.Queue.Upcoming;
            // Only what changed: the list keeps its scroll while autoplay appends.
            var same = upcoming.Count >= _upcoming.Count && _upcoming.Select((item, i) => upcoming[i].Id == item.Id).All(x => x);
            if (same)
            {
                foreach (var item in upcoming.Skip(_upcoming.Count)) _upcoming.Add(item);
            }
            else
            {
                _upcoming.Clear();
                foreach (var item in upcoming) _upcoming.Add(item);
            }
        }

        MoreSkeleton.Content = Playback.IsExtending ? Skeletons.Rows(3) : null;
        EndNote.Visibility = !Playback.Autoplay && Playback.Queue.Repeat == RepeatMode.Off ? Visibility.Visible : Visibility.Collapsed;
        EndNote.Text = _upcoming.Count == 0
            ? "Turn on Autoplay to keep going with songs like this one."
            : "The queue ends here. Autoplay would keep going with songs like the last one.";
        RenderQueueHeader();
    }

    private void RenderQueueHeader()
    {
        UpNextTitle.Text = _upcoming.Count == 0 ? "Nothing up next" : "Up Next";
        UndoLink.Visibility = _cleared is not null ? Visibility.Visible : Visibility.Collapsed;
        ClearLink.Visibility = _cleared is null && _upcoming.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnUpNextLoaded(object sender, RoutedEventArgs e)
    {
        _queueScroller ??= Descendant<ScrollViewer>(UpNext);
        if (_queueScroller is { } scroller)
        {
            // Near the end of the list, Autoplay fetches more (Mac: the queue never runs dry).
            scroller.ViewChanged += (_, _) =>
            {
                if (scroller.ScrollableHeight > 0 && scroller.VerticalOffset > scroller.ScrollableHeight - 400)
                {
                    _ = Playback.LoadMoreAsync();
                }
            };
        }
    }

    private void OnUpNextClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is QueueItem item) _ = Playback.JumpAsync(item.Id);
    }

    private void OnUpNextContext(UIElement sender, ContextRequestedEventArgs args)
    {
        if (args.OriginalSource is not FrameworkElement { DataContext: QueueItem item })
        {
            return;
        }

        var menu = SongMenu.Build(item.Song, [.. Playback.Queue.Items.Select(i => i.Song)]);
        var remove = new MenuFlyoutItem { Text = "Remove from queue", Icon = new FontIcon { FontFamily = App.IconFont, Glyph = "" } };
        remove.Click += (_, _) => Playback.Remove(item.Id);
        menu.Items.Insert(0, remove);
        menu.Items.Insert(1, new MenuFlyoutSeparator());
        if (args.TryGetPosition(UpNext, out var at)) menu.ShowAt(UpNext, at);
        else menu.ShowAt(UpNext);
        args.Handled = true;
    }

    private void OnDragStarting(object sender, DragItemsStartingEventArgs e)
    {
        _dragging = true;
        _dragged = e.Items.FirstOrDefault() as QueueItem;
        _dragFrom = _dragged is null ? -1 : _upcoming.IndexOf(_dragged);
    }

    private void OnDragCompleted(ListViewBase sender, DragItemsCompletedEventArgs args)
    {
        _dragging = false;
        if (_dragged is { } item && _dragFrom >= 0 && _upcoming.IndexOf(item) is var to and >= 0 && to != _dragFrom)
        {
            Playback.MoveUpcoming(_dragFrom, to);
        }

        _dragged = null;
        RenderQueue();
    }

    private void OnShuffleClick(object sender, RoutedEventArgs e) => Playback.SetShuffle(ShuffleToggle.IsChecked == true);

    private void OnRepeatClick(object sender, RoutedEventArgs e) => Playback.CycleRepeat();

    private void OnTransportShuffleClick(object sender, RoutedEventArgs e) => Playback.SetShuffle(TransportShuffleToggle.IsChecked == true);

    private void OnTransportRepeatClick(object sender, RoutedEventArgs e) => Playback.CycleRepeat();

    private void OnAutoplayClick(object sender, RoutedEventArgs e) => Playback.SetAutoplay(AutoplayToggle.IsChecked == true);

    private void OnClearClick(object sender, RoutedEventArgs e)
    {
        _cleared = [.. Playback.Queue.Upcoming.Select(i => i.Song)];
        Playback.ClearUpcoming();
        _undoTimer.Start();
        RenderQueueHeader();
    }

    /// <summary>Autoplay may have filled the queue again since; what was cleared comes back in its place.</summary>
    private void OnUndoClick(object sender, RoutedEventArgs e)
    {
        if (_cleared is not { } songs) return;
        _undoTimer.Stop();
        _cleared = null;
        Playback.ClearUpcoming();
        Playback.AddToQueue(songs);
    }

    // MARK: controls

    private void OnPlayClick(object sender, RoutedEventArgs e)
    {
        if (VideoIsMedia)
        {
            VideoPlayer.TogglePlay();
            RenderPlayState();
            if (_stage)
            {
                ShowStageControls();
            }

            return;
        }

        Playback.Toggle();
    }

    private void OnPrevClick(object sender, RoutedEventArgs e)
    {
        StopVideo(resumeMusic: true);
        _ = Playback.PreviousAsync();
    }

    private void OnNextClick(object sender, RoutedEventArgs e)
    {
        StopVideo(resumeMusic: false);
        _ = Playback.NextAsync();
    }

    private void OnVolumeChanged(object sender, Microsoft.UI.Xaml.Controls.Primitives.RangeBaseValueChangedEventArgs e)
    {
        if (_syncingVolume)
        {
            return;
        }

        ApplyVolume(e.NewValue);
    }

    /// <summary>Sets the one volume the player bar, Now Playing, the stage and the video share.</summary>
    private void ApplyVolume(double value)
    {
        var percent = Math.Clamp(value, 0, 100);
        Playback.SetVolumePercent(percent);
        VideoPlayer.SetVolume(percent);
        App.SetVolume(percent);
        SyncVolumeSliders(percent);
    }

    /// <summary>Moves both volume sliders without their own handlers echoing the change back.</summary>
    private void SyncVolumeSliders(double value)
    {
        var percent = Math.Clamp(value, 0, 100);
        var previous = _syncingVolume;
        _syncingVolume = true;
        try
        {
            Volume.Value = percent;
            StageVolume.Value = percent;
        }
        finally
        {
            _syncingVolume = previous;
        }
    }

    private void OnLikeClick(object sender, RoutedEventArgs e)
    {
        if (Playback.CurrentSong is { } song) App.Library.ToggleLike(song);
    }

    private void OnArtistClick(object sender, RoutedEventArgs e)
    {
        if (Playback.CurrentSong?.Artists.FirstOrDefault(a => a.Id is not null) is { Id: { } id })
        {
            Navigator.Go(typeof(ArtistPage), id);
        }
    }

    private void OnMoreClick(object sender, RoutedEventArgs e)
    {
        if (Playback.CurrentSong is { } song)
        {
            var menu = SongMenu.Build(song, [.. Playback.Queue.Items.Select(i => i.Song)]);
            menu.Items.Insert(0, BuildSleepMenu());
            menu.Items.Insert(1, new MenuFlyoutSeparator());
            menu.ShowAt(MoreButton);
        }
    }

    /// <summary>The top bar's pill opens the same timer choices, without going through More.</summary>
    private void OnSleepPillClick(object sender, RoutedEventArgs e)
    {
        var menu = new MenuFlyout();
        AddSleepItems(menu.Items);
        menu.ShowAt(SleepPill);
    }

    private MenuFlyoutSubItem BuildSleepMenu()
    {
        var submenu = new MenuFlyoutSubItem
        {
            Text = "Sleep timer",
            Icon = new FontIcon { FontFamily = App.IconFont, Glyph = "\uE708" },
        };
        AddSleepItems(submenu.Items);
        return submenu;
    }

    /// <summary>The presets, Off and End of song. A fresh menu is built each time, so the
    /// check marks always say what is really set.</summary>
    private void AddSleepItems(IList<MenuFlyoutItemBase> items)
    {
        var off = new ToggleMenuFlyoutItem
        {
            Text = "Off",
            IsChecked = !Playback.IsSleepArmed,
        };
        off.Click += (_, _) => Playback.CancelSleep();
        items.Add(off);
        items.Add(new MenuFlyoutSeparator());

        foreach (var minutes in PlaybackService.SleepPresets)
        {
            var item = new ToggleMenuFlyoutItem
            {
                Text = $"{minutes} minutes",
                IsChecked = Playback.SleepMinutes == minutes,
            };
            var chosen = minutes;
            item.Click += (_, _) => Playback.SleepIn(chosen);
            items.Add(item);
        }

        items.Add(new MenuFlyoutSeparator());
        var end = new ToggleMenuFlyoutItem
        {
            Text = "End of song",
            IsChecked = Playback.SleepAtEnd,
        };
        end.Click += (_, _) =>
        {
            if (Playback.SleepAtEnd)
            {
                Playback.CancelSleep();
            }
            else
            {
                Playback.SleepAtEndOfSong();
            }
        };
        items.Add(end);
    }

    /// <summary>The pill carries the countdown once a timer is set.</summary>
    private void UpdateSleepPill()
    {
        var label = Playback.SleepLabel;
        SleepPill.Visibility = label is null ? Visibility.Collapsed : Visibility.Visible;
        if (label is not null)
        {
            SleepPillText.Text = label;
        }

        ToolTipService.SetToolTip(SleepPill, label is null ? "Sleep timer" : $"Sleep timer: {label}");
    }

    private void OnOutputClick(object sender, RoutedEventArgs e) => AudioOutputMenu.Show(OutputButton);

    /// <summary>The overlay is the player in miniature: leaving the full page first keeps
    /// the library from sitting behind it in a second player view.</summary>
    private void OnMiniClick(object sender, RoutedEventArgs e)
    {
        App.Shell?.ShowMiniPlayer();
        Close();
    }

    private void OnRetryClick(object sender, RoutedEventArgs e) => Playback.Toggle();

    private void OnQueueToggleClick(object sender, RoutedEventArgs e)
    {
        _queueOpen = QueueToggle.IsChecked == true;
        if (_queueOpen)
        {
            _lyricsOpen = false;
        }

        ApplyLayout();
    }

    private void OnLyricsToggleClick(object sender, RoutedEventArgs e)
    {
        _lyricsOpen = LyricsToggle.IsChecked == true;
        if (_lyricsOpen)
        {
            _queueOpen = false;
        }

        ApplyLayout();
        if (_lyricsOpen)
        {
            _lyrics?.PlayEntrance();
            _lyrics?.SetPosition(MediaPosition);
            _lyrics?.Follow();
        }
        else
        {
            _lyrics?.Pause();
        }
    }

    private void OnMuteClick(object sender, RoutedEventArgs e)
    {
        if (VideoIsMedia)
        {
            VideoPlayer.IsMuted = !VideoPlayer.IsMuted;
            return;
        }

        Playback.SetMuted(!Playback.IsMuted);
    }

    private void OnCloseClick(object sender, RoutedEventArgs e) => Close();

    private void Close() => App.Shell?.CloseNowPlaying();

    // MARK: the music video

    /// <summary>Whether the loaded video is what the listener is hearing right now.</summary>
    private bool VideoIsMedia => VideoSession.IsCurrentSong(Playback.CurrentSong);

    /// <summary>The shell's Convert to Video: play this video here, over the current song.</summary>
    public void ShowVideo(Video video)
    {
        if (Playback.CurrentSong is not { } song)
        {
            return;
        }

        _videoSearchingFor = null;
        // Play sets the session before its first await, so the picture has somewhere to go
        // at once while the stream opens behind it.
        VideoSession.Play(song, video);
        SetVideoPicture(true);

        // The clip and the song's word-for-word lyrics belong together: open the lyrics
        // pane beside it on a wide window, unless the listener already has a pane open.
        if (_wide && !_lyricsOpen && !_queueOpen)
        {
            _lyricsOpen = true;
            ApplyLayout();
            _lyrics?.PlayEntrance();
            _lyrics?.SetPosition(VideoPlayer.Position);
            _lyrics?.Follow();
        }
    }

    private async void OnVideoToggleClick(object sender, RoutedEventArgs e)
    {
        if (_videoMode)
        {
            // Picture off, sound on: the video keeps playing behind the artwork.
            SetVideoPicture(false);
            return;
        }

        if (VideoIsMedia)
        {
            SetVideoPicture(true);
            return;
        }

        if (Playback.CurrentSong is not { } song)
        {
            SetVideoPicture(false);
            return;
        }

        await PlayVideoForSongAsync(song);
    }

    /// <summary>Finds the song's official music video and plays it in the cover's place.</summary>
    private async System.Threading.Tasks.Task PlayVideoForSongAsync(Song song)
    {
        if (_videoSearchingFor == song.Id)
        {
            return;
        }

        _videoSearchingFor = song.Id;
        VideoToggle.IsEnabled = false;
        App.Shell?.Note($"Searching for the music video of “{song.Title}”…");
        Video? video = null;
        try
        {
            video = await VideoConvert.FindAsync(song);
        }
        catch (Exception)
        {
            // The note below says it could not be found.
        }

        _videoSearchingFor = null;
        VideoToggle.IsEnabled = true;
        if (Playback.CurrentSong?.Id != song.Id)
        {
            return; // the song changed while the search was running
        }

        if (video is null)
        {
            App.Shell?.Note("No matching music video was found for this song.");
            return;
        }

        ShowVideo(video);
    }

    /// <summary>Shows the video's picture in the artwork's place, or puts the artwork back.</summary>
    private void SetVideoPicture(bool show)
    {
        _videoMode = show && VideoIsMedia;
        VideoToggle.IsChecked = _videoMode;
        ApplyLayout();
        RenderPlayState();
        SyncVideoOverlay();
        if (_videoMode)
        {
            OnVideoTick();
        }
        else if (!VideoIsMedia)
        {
            OnPositionTick();
        }

        _lyrics?.SetPosition(MediaPosition);
        _lyrics?.Follow();
    }

    /// <summary>Stops the video for good; the song and its artwork come back.</summary>
    private void StopVideo(bool resumeMusic = true)
    {
        var inSession = VideoSession.SongId is not null || VideoSession.VideoId is not null;
        if (!inSession && !_stage)
        {
            return;
        }

        if (inSession)
        {
            VideoSession.Stop(resumeMusic);
        }

        // VideoSession.Stop raises Changed, which cleans up through OnVideoChanged; the stage
        // and the picture are reset here too so a session the player already dropped still
        // leaves the stage and the artwork comes back.
        if (_stage)
        {
            _stage = false;
            _fullScreen = false;
            _stageHideTimer.Stop();
            App.Shell?.SetVideoFullScreen(false);
            VideoStage.Visibility = Visibility.Collapsed;
            VideoPlayer.Detach(StageSurface);
        }

        _videoMode = false;
        VideoToggle.IsChecked = false;
        if (VideoPlayer.IsAttached(VideoSurface))
        {
            VideoPlayer.Detach(VideoSurface);
        }

        ApplyLayout();
        RenderPlayState();
        SyncVideoOverlay();
        SyncStage();
        OnVideoTick();
        OnPositionTick();
    }

    private void OnVideoChanged()
    {
        VideoSession.Prune();
        if (!VideoIsMedia)
        {
            var dirty = _videoMode || _stage || VideoToggle.IsChecked == true
                || VideoPlayer.IsAttached(VideoSurface) || VideoPlayer.IsAttached(StageSurface);
            if (dirty)
            {
                if (_stage)
                {
                    _stage = false;
                    _fullScreen = false;
                    _stageHideTimer.Stop();
                    App.Shell?.SetVideoFullScreen(false);
                    VideoStage.Visibility = Visibility.Collapsed;
                    VideoPlayer.Detach(StageSurface);
                }

                _videoMode = false;
                VideoToggle.IsChecked = false;
                if (VideoPlayer.IsAttached(VideoSurface))
                {
                    VideoPlayer.Detach(VideoSurface);
                }

                ApplyLayout();
                RenderPlayState();
                SyncVideoOverlay();
                SyncStage();
                OnPositionTick();
            }

            return;
        }

        if (VideoPlayer.Error is not null)
        {
            App.Shell?.Note("This music video didn't play.");
            StopVideo();
            return;
        }

        RenderPlayState();
        SyncVideoOverlay();
        SyncStage();
        OnVideoTick();
    }

    private void OnVideoTick()
    {
        if (!VideoIsMedia)
        {
            if (_videoMode)
            {
                SetVideoPicture(false);
            }

            return;
        }

        var duration = VideoPlayer.Duration;
        var position = VideoPlayer.Position;
        if (duration > 0)
        {
            if (!_scrubbing)
            {
                Scrubber.Maximum = duration;
                Scrubber.Value = Math.Clamp(position, 0, duration);
                UpdateTimes(Scrubber.Value);
            }

            if (!_stageScrubbing)
            {
                StageScrubber.Maximum = duration;
                StageScrubber.Value = Math.Clamp(position, 0, duration);
                UpdateStageTimes(StageScrubber.Value);
            }
        }
        else
        {
            UpdateTimes(position);
            UpdateStageTimes(position);
        }

        _lyrics?.SetPosition(position);
        _lyrics?.Follow();
    }

    private void UpdateStageTimes(double position)
    {
        var duration = VideoPlayer.Duration;
        StageElapsed.Text = Format(position);
        StageRemaining.Text = "-" + Format(Math.Max(0, duration - position));
    }

    private void OnVideoEnded()
    {
        if (!VideoIsMedia)
        {
            return;
        }

        var song = Playback.CurrentSong;
        StopVideo(resumeMusic: false);
        // The video's sound is over, so the song waits paused where it was instead of
        // starting again from the top.
        if (song is not null && Playback.CurrentSong?.Id == song.Id)
        {
            Playback.Pause();
        }
    }

    // MARK: the video stage, overlay and settings

    private void SyncVideoOverlay()
    {
        var video = VideoSession.Current;
        var busy = video is not null && VideoPlayer.Error is null
            && (VideoPlayer.IsLoading || VideoPlayer.IsBuffering);
        VideoBusy.IsActive = busy;
        VideoBusy.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;

        var caption = VideoPlayer.CurrentCaption;
        VideoCaptionText.Text = caption;
        VideoCaptionBox.Visibility = caption.Length > 0 && _videoMode && VideoIsMedia && !_stage
            ? Visibility.Visible
            : Visibility.Collapsed;
        SyncStageIcons();
    }

    private void SyncStage()
    {
        var video = VideoSession.Current;
        var song = Playback.CurrentSong;
        StageTitle.Text = video?.Title ?? song?.Title ?? "";
        var artist = song?.ArtistLine ?? "";
        StageSubtitle.Text = song is null ? ""
            : string.IsNullOrWhiteSpace(artist) ? song.Title : $"{song.Title} · {artist}";

        var playing = VideoPlayer.IsPlaying;
        var busy = video is not null && VideoPlayer.Error is null
            && (VideoPlayer.IsLoading || VideoPlayer.IsBuffering);
        StagePlayIcon.Glyph = playing ? "\uF8AE" : "\uF5B0";
        StagePlayIcon.Visibility = busy ? Visibility.Collapsed : Visibility.Visible;
        StageLoadingRing.IsActive = busy;
        StageLoadingRing.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
        var playLabel = playing ? "Pause" : "Play";
        ToolTipService.SetToolTip(StagePlayButton, $"{playLabel} (K)");
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(StagePlayButton, playLabel);

        StagePrevButton.IsEnabled = song is not null;
        StageNextButton.IsEnabled = Playback.CanNext;

        var muted = VideoPlayer.IsMuted;
        StageMuteIcon.Glyph = muted ? "\uE74F" : "\uE767";
        var muteLabel = muted ? "Unmute (M)" : "Mute (M)";
        ToolTipService.SetToolTip(StageMuteButton, muteLabel);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(StageMuteButton, muted ? "Unmute" : "Mute");

        StageBusy.IsActive = busy;
        StageBusy.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
        var caption = VideoPlayer.CurrentCaption;
        StageCaptionText.Text = caption;
        StageCaptionBox.Visibility = caption.Length > 0 ? Visibility.Visible : Visibility.Collapsed;

        if (Math.Abs(StageVolume.Value - App.Volume) > 0.01)
        {
            SyncVolumeSliders(App.Volume);
        }

        SyncStageIcons();
        if (VideoIsMedia && !playing)
        {
            ShowStageControls();
        }
    }

    private void SyncStageIcons()
    {
        var accent = (Brush)Application.Current.Resources["AccentTextFillColorPrimaryBrush"];
        var white = new SolidColorBrush(Colors.White);

        var theaterGlyph = _stage && !_fullScreen ? "\uE9A6" : "\uE7F4";
        var fullGlyph = _stage && _fullScreen ? "\uE73F" : "\uE740";
        VideoTheaterIcon.Glyph = StageTheaterIcon.Glyph = theaterGlyph;
        VideoFullScreenIcon.Glyph = StageFullScreenIcon.Glyph = fullGlyph;

        var theaterLabel = _stage && !_fullScreen ? "Exit theater mode" : "Theater mode";
        var fullLabel = _stage && _fullScreen ? "Exit full screen" : "Full screen";
        SetButtonLabel(VideoTheaterButton, theaterLabel, "T");
        SetButtonLabel(StageTheaterButton, theaterLabel, "T");
        SetButtonLabel(VideoFullScreenButton, fullLabel, "F");
        SetButtonLabel(StageFullScreenButton, fullLabel, "F");

        VideoCaptionsButton.Foreground = VideoPlayer.CaptionsOn ? accent : white;
        StageCaptionsIcon.Foreground = VideoPlayer.CaptionsOn ? accent : white;
        StageLyricsIcon.Foreground = _lyricsOpen ? accent : white;
    }

    private static void SetButtonLabel(Button button, string label, string key)
    {
        ToolTipService.SetToolTip(button, $"{label} ({key})");
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(button, label);
    }

    private void EnterStage(bool fullScreen)
    {
        if (!VideoIsMedia)
        {
            return;
        }

        _stage = true;
        _fullScreen = fullScreen;
        _videoMode = true;
        ApplyLayout();
        VideoPlayer.Attach(StageSurface);
        App.Shell?.SetVideoFullScreen(fullScreen);
        SyncStage();
        OnVideoTick();
        ShowStageControls();
    }

    private void ExitStage()
    {
        if (!_stage)
        {
            return;
        }

        _stage = false;
        _fullScreen = false;
        _stageHideTimer.Stop();
        App.Shell?.SetVideoFullScreen(false);
        VideoStage.Visibility = Visibility.Collapsed;
        VideoPlayer.Detach(StageSurface);
        // ApplyLayout puts the page back and re-attaches VideoSurface when the picture still shows.
        ApplyLayout();
        SyncStage();
        RenderPlayState();
        SyncVideoOverlay();
        _lyrics?.SetPosition(MediaPosition);
        _lyrics?.Follow();
    }

    private void SetStageMode(bool fullScreen)
    {
        if (!_stage)
        {
            EnterStage(fullScreen);
            return;
        }

        if (_fullScreen == fullScreen)
        {
            ExitStage();
            return;
        }

        _fullScreen = fullScreen;
        App.Shell?.SetVideoFullScreen(fullScreen);
        ApplyLayout();
        SyncStage();
        ShowStageControls();
    }

    private void ShowStageControls()
    {
        if (!_stage)
        {
            return;
        }

        StageChrome.Opacity = 1;
        StageChrome.IsHitTestVisible = true;
        StageControls.Opacity = 1;
        StageControls.IsHitTestVisible = true;
        _stageHideTimer.Stop();
        if (VideoPlayer.IsPlaying && !_stageScrubbing && !_settingsOpen)
        {
            _stageHideTimer.Start();
        }
    }

    private void HideStageControls()
    {
        if (!_stage || !VideoPlayer.IsPlaying || _stageScrubbing || _settingsOpen)
        {
            return;
        }

        _stageHideTimer.Stop();
        StageChrome.Opacity = 0;
        StageChrome.IsHitTestVisible = false;
        StageControls.Opacity = 0;
        StageControls.IsHitTestVisible = false;
    }

    private void OnStagePointerMoved(object sender, PointerRoutedEventArgs e)
    {
        if (IsOnStageControl(e.OriginalSource))
        {
            _stageHideTimer.Stop();
            return;
        }

        ShowStageControls();
    }

    private void OnStagePointerExited(object sender, PointerRoutedEventArgs e)
    {
        if (VideoPlayer.IsPlaying && !_stageScrubbing && !_settingsOpen)
        {
            HideStageControls();
        }
    }

    private void OnStageTapped(object sender, TappedRoutedEventArgs e)
    {
        if (IsOnStageControl(e.OriginalSource) || !VideoIsMedia)
        {
            return;
        }

        VideoPlayer.TogglePlay();
        RenderPlayState();
        ShowStageControls();
    }

    private void OnStageDoubleTapped(object sender, DoubleTappedRoutedEventArgs e)
    {
        if (IsOnStageControl(e.OriginalSource) || !VideoIsMedia)
        {
            return;
        }

        // The double tap's first tap already toggled; put it back.
        VideoPlayer.TogglePlay();
        SetStageMode(true);
    }

    private void OnStageControlsEntered(object sender, PointerRoutedEventArgs e)
    {
        _stageHideTimer.Stop();
    }

    private void OnStageControlsExited(object sender, PointerRoutedEventArgs e)
    {
        if (_stage && VideoPlayer.IsPlaying && !_stageScrubbing && !_settingsOpen)
        {
            _stageHideTimer.Stop();
            _stageHideTimer.Start();
        }
    }

    private bool IsOnStageControl(object source)
    {
        for (var element = source as DependencyObject; element is not null && element != VideoStage;
             element = VisualTreeHelper.GetParent(element))
        {
            if (element == StageChrome || element == StageControls || element == StageLyricsHost)
            {
                return true;
            }
        }

        return false;
    }

    private bool IsOnVideoOverlayControl(object source)
    {
        for (var element = source as DependencyObject; element is not null && element != VideoBox;
             element = VisualTreeHelper.GetParent(element))
        {
            if (element == VideoOverlayControls)
            {
                return true;
            }
        }

        return false;
    }

    private void OnStageBackClick(object sender, RoutedEventArgs e) => ExitStage();

    private void OnStageBackTenClick(object sender, RoutedEventArgs e)
    {
        VideoPlayer.Skip(-10);
        ShowStageControls();
    }

    private void OnStageAheadTenClick(object sender, RoutedEventArgs e)
    {
        VideoPlayer.Skip(10);
        ShowStageControls();
    }

    private void OnStageLyricsClick(object sender, RoutedEventArgs e)
    {
        _lyricsOpen = !_lyricsOpen;
        if (_lyricsOpen)
        {
            _queueOpen = false;
        }

        ApplyLayout();
        if (_lyricsOpen)
        {
            _lyrics?.PlayEntrance();
            _lyrics?.SetPosition(MediaPosition);
            _lyrics?.Follow();
        }
        else
        {
            _lyrics?.Pause();
        }

        SyncStage();
        ShowStageControls();
    }

    private void OnCloseVideoClick(object sender, RoutedEventArgs e) => StopVideo();

    private void OnTheaterClick(object sender, RoutedEventArgs e)
    {
        if (VideoIsMedia)
        {
            SetStageMode(false);
        }
    }

    private void OnFullScreenClick(object sender, RoutedEventArgs e)
    {
        if (VideoIsMedia)
        {
            SetStageMode(true);
        }
    }

    private void OnVideoTapped(object sender, TappedRoutedEventArgs e)
    {
        if (!IsOnVideoOverlayControl(e.OriginalSource) && VideoIsMedia)
        {
            VideoPlayer.TogglePlay();
        }
    }

    private void OnVideoDoubleTapped(object sender, DoubleTappedRoutedEventArgs e)
    {
        if (!IsOnVideoOverlayControl(e.OriginalSource) && VideoIsMedia)
        {
            // The double tap's first tap already toggled; put it back.
            VideoPlayer.TogglePlay();
            SetStageMode(true);
        }
    }

    private async void OnCaptionsClick(object sender, RoutedEventArgs e) => await ToggleCaptionsAsync();

    private async void OnVideoSettingsOpening(object sender, object e)
    {
        if (sender is not MenuFlyout menu)
        {
            return;
        }

        _settingsOpen = true;
        _stageHideTimer.Stop();
        var generation = ++_settingsGeneration;
        menu.Items.Clear();

        var quality = new MenuFlyoutSubItem
        {
            Text = "Quality",
            Icon = new FontIcon { FontFamily = App.IconFont, Glyph = "\uE9E9" },
        };
        quality.Items.Add(QualityItem("Auto", 0));
        foreach (var height in VideoPlayer.Qualities.Select(q => q.Height).Distinct())
        {
            quality.Items.Add(QualityItem($"{height}p", height));
        }

        menu.Items.Add(quality);

        var speed = new MenuFlyoutSubItem
        {
            Text = "Speed",
            Icon = new FontIcon { FontFamily = App.IconFont, Glyph = "\uEC4A" },
        };
        foreach (var value in VideoSpeeds)
        {
            var item = new RadioMenuFlyoutItem
            {
                Text = value == 1 ? "Normal" : $"{value}x",
                GroupName = "VideoSpeed",
                IsChecked = Math.Abs(VideoPlayer.Speed - value) < 0.01,
            };
            item.Click += (_, _) => VideoPlayer.SetSpeed(value);
            speed.Items.Add(item);
        }

        menu.Items.Add(speed);

        if (VideoPlayer.CaptionTracks.Length == 0)
        {
            await VideoPlayer.LoadCaptionTracksAsync();
        }

        if (generation != _settingsGeneration || !_settingsOpen)
        {
            return;
        }

        var captions = new MenuFlyoutSubItem
        {
            Text = "Captions",
            Icon = new FontIcon { FontFamily = App.IconFont, Glyph = "\uED1E" },
        };
        if (VideoPlayer.CaptionTracks.Length == 0)
        {
            captions.Items.Add(new MenuFlyoutItem { Text = "No captions", IsEnabled = false });
        }
        else
        {
            var off = new RadioMenuFlyoutItem
            {
                Text = "Off",
                GroupName = "VideoCaptions",
                IsChecked = !VideoPlayer.CaptionsOn,
            };
            off.Click += (_, _) =>
            {
                if (VideoPlayer.CaptionsOn) _ = VideoPlayer.ToggleCaptionsAsync();
            };
            captions.Items.Add(off);
            foreach (var track in VideoPlayer.CaptionTracks)
            {
                var item = new RadioMenuFlyoutItem
                {
                    Text = track.IsAutomatic ? $"{track.Name} (auto)" : track.Name,
                    GroupName = "VideoCaptions",
                    IsChecked = VideoPlayer.CaptionsOn && VideoPlayer.CaptionTrack == track,
                };
                item.Click += (_, _) => _ = VideoPlayer.SelectCaptionAsync(track);
                captions.Items.Add(item);
            }
        }

        menu.Items.Add(captions);
    }

    private RadioMenuFlyoutItem QualityItem(string text, int height)
    {
        var item = new RadioMenuFlyoutItem
        {
            Text = text,
            GroupName = "VideoQuality",
            IsChecked = VideoPlayer.Quality == height,
        };
        item.Click += (_, _) => _ = VideoPlayer.SetQualityAsync(height);
        return item;
    }

    private void OnVideoSettingsClosed(object sender, object e)
    {
        _settingsOpen = false;
        _settingsGeneration++;
        ShowStageControls();
    }

    // MARK: shortcuts

    /// <summary>The player's shortcuts, while Now Playing is open and nothing that types has focus.</summary>
    public bool HandleKey(VirtualKey key)
    {
        var video = VideoIsMedia;
        switch (key)
        {
            case VirtualKey.Space:
            case VirtualKey.K:
                if (video)
                {
                    VideoPlayer.TogglePlay();
                    RenderPlayState();
                    if (_stage) ShowStageControls();
                }
                else
                {
                    Playback.Toggle();
                }
                return true;

            case VirtualKey.J when video:
                VideoPlayer.Skip(-10);
                if (_stage) ShowStageControls();
                return true;

            case VirtualKey.L when video:
                VideoPlayer.Skip(10);
                if (_stage) ShowStageControls();
                return true;

            case VirtualKey.Left when video:
                VideoPlayer.Skip(-5);
                if (_stage) ShowStageControls();
                return true;

            case VirtualKey.Right when video:
                VideoPlayer.Skip(5);
                if (_stage) ShowStageControls();
                return true;

            case VirtualKey.Up:
                ApplyVolume(App.Volume + 5);
                return true;

            case VirtualKey.Down:
                ApplyVolume(App.Volume - 5);
                return true;

            case VirtualKey.M:
                if (video)
                {
                    VideoPlayer.IsMuted = !VideoPlayer.IsMuted;
                }
                else
                {
                    Playback.SetMuted(!Playback.IsMuted);
                }
                return true;

            case VirtualKey.F when video:
                SetStageMode(true);
                return true;

            case VirtualKey.T when video:
                SetStageMode(false);
                return true;

            case VirtualKey.C when video:
                _ = ToggleCaptionsAsync();
                return true;

            default:
                return false;
        }
    }

    /// <summary>Esc leaves the video stage first, then closes the player.</summary>
    public bool HandleEscape()
    {
        if (_stage)
        {
            ExitStage();
        }
        else
        {
            Close();
        }

        return true;
    }

    private async System.Threading.Tasks.Task ToggleCaptionsAsync()
    {
        await VideoPlayer.ToggleCaptionsAsync();
        if (VideoPlayer.CaptionTracks.Length == 0)
        {
            App.Shell?.Note("This video has no captions");
        }

        ShowStageControls();
    }

    // MARK: layout

    private void OnRootSizeChanged(object sender, SizeChangedEventArgs e)
    {
        // The blooms are larger than the page so their edges never show as they drift.
        var mx = e.NewSize.Width * 0.35;
        var my = e.NewSize.Height * 0.35;
        BlobA.Margin = BlobB.Margin = new Thickness(-mx, -my, -mx, -my);
        // The blurred cover is extra large so its soft edges never show as the live mesh
        // pans, zooms and tilts over time.
        BackdropArt.Margin = new Thickness(-e.NewSize.Width * 0.16, -e.NewSize.Height * 0.16, -e.NewSize.Width * 0.16, -e.NewSize.Height * 0.16);
        var wasStageRoom = _stageRoom;
        _stageRoom = e.NewSize.Width >= 1000;
        var wide = e.NewSize.Width >= 900 && e.NewSize.Height >= 560;
        if (wide != _wide || _stageRoom != wasStageRoom)
        {
            _wide = wide;
            ApplyLayout();
        }

        if (_videoMode)
        {
            FitVideoBox();
        }
    }

    /// <summary>Wide: the player left, the queue panel beside it. Narrow: one column, the queue
    /// taking the cover's place with a compact header above it. A music video playing beside
    /// an open panel widens the player's column so the picture stays generous.</summary>
    private void ApplyLayout()
    {
        QueueToggle.IsChecked = _queueOpen;
        LyricsToggle.IsChecked = _lyricsOpen;
        var open = _queueOpen || _lyricsOpen;

        PlaceQueuePanel();
        PlaceLyricsPanel();

        QueuePanel.Visibility = _queueOpen && !_stage ? Visibility.Visible : Visibility.Collapsed;
        LyricsView.Visibility = _lyricsOpen ? Visibility.Visible : Visibility.Collapsed;
        Layout.ColumnSpacing = _wide && open && !_stage ? 52 : 0;
        if (_wide)
        {
            ShowCompactCover(false);
        }
        else
        {
            ShowCompactCover(open);
        }

        UpdatePlayerColumns();
        ApplyMediaVisibility(open);
        ApplyStageLayout();

        // The metadata, scrubber and transport are a single host whose width follows the
        // artwork, so all four share the cover's left and right edges; when the cover is
        // replaced by the narrow panel the host stretches to the column instead.
        FitVideoBox();
        SyncPlayerControls();
        DispatcherQueue.TryEnqueue(SyncPlayerControls);
    }

    /// <summary>Where the player and its side panel sit and how wide each one is.</summary>
    private void UpdatePlayerColumns()
    {
        var open = _queueOpen || _lyricsOpen;
        if (_wide && !_stage)
        {
            PanelColumn.Width = open ? new GridLength(1, GridUnitType.Star) : new GridLength(0);
            PlayerColumn.Width = open && _videoMode
                ? new GridLength(1.45, GridUnitType.Star)
                : new GridLength(1, GridUnitType.Star);
        }
        else
        {
            PanelColumn.Width = new GridLength(0);
            PlayerColumn.Width = new GridLength(1, GridUnitType.Star);
        }
    }

    /// <summary>The artwork or the video picture takes the media row when there is room for it;
    /// in a narrow window with a panel open the panel takes that place, as before.</summary>
    private void ApplyMediaVisibility(bool open)
    {
        var media = _wide || !open;
        var video = _videoMode && VideoIsMedia && !_stage;
        if (video)
        {
            if (!VideoPlayer.IsAttached(VideoSurface))
            {
                VideoPlayer.Attach(VideoSurface);
            }
        }
        else if (VideoPlayer.IsAttached(VideoSurface))
        {
            VideoPlayer.Detach(VideoSurface);
        }

        CoverBox.Visibility = media && !video ? Visibility.Visible : Visibility.Collapsed;
        VideoBox.Visibility = media && video ? Visibility.Visible : Visibility.Collapsed;
        Cover.Visibility = video ? Visibility.Collapsed : Visibility.Visible;
        CoverGlyph.Visibility = video ? Visibility.Collapsed : Visibility.Visible;
        if (media)
        {
            CoverRow.Height = new GridLength(1, GridUnitType.Star);
            NarrowQueueRow.Height = new GridLength(0);
        }
        else
        {
            CoverRow.Height = new GridLength(0);
            NarrowQueueRow.Height = new GridLength(1, GridUnitType.Star);
        }
    }

    /// <summary>The stage's own layout: opaque overlay, and lyrics beside the picture when the
    /// listener has them open and the window is wide enough for a second column.</summary>
    private void ApplyStageLayout()
    {
        VideoStage.Visibility = _stage ? Visibility.Visible : Visibility.Collapsed;
        var lyrics = _stage && _lyricsOpen && _stageRoom;
        StageLyricsColumn.Width = lyrics
            ? new GridLength(Math.Clamp(Root.ActualWidth * 0.30, 320, 420))
            : new GridLength(0);
        StageLyricsHost.Visibility = lyrics ? Visibility.Visible : Visibility.Collapsed;
        SyncStageIcons();
    }

    /// <summary>Keeps the music video 16:9 and as large as the media area allows, up to 880 wide.</summary>
    private void FitVideoBox()
    {
        if (MediaArea.ActualWidth <= 0 || MediaArea.ActualHeight <= 0)
        {
            return;
        }

        var maxWidth = Math.Min(880, MediaArea.ActualWidth);
        var byHeight = Math.Max(0, (MediaArea.ActualHeight - 12) * 16 / 9);
        var width = Math.Min(maxWidth, byHeight);
        width = Math.Max(Math.Min(260, maxWidth), width);
        if (width <= 0)
        {
            return;
        }

        VideoBox.Width = Math.Floor(width);
        VideoBox.Height = Math.Floor(width * 9 / 16);
        SyncPlayerControls();
    }

    private void OnMediaAreaSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (_videoMode)
        {
            FitVideoBox();
        }
    }

    private void OnCoverBoxSizeChanged(object sender, SizeChangedEventArgs e) => SyncPlayerControls();

    private void OnPlayerPanelSizeChanged(object sender, SizeChangedEventArgs e) => SyncPlayerControls();

    /// <summary>
    /// Keeps the player controls aligned to the artwork: in the cover layout the controls
    /// take the cover's rendered width (centered on the same axis, so title, scrubber and
    /// transport all end where the cover ends); when the cover gives way to the narrow
    /// queue/lyrics panel, they stretch to the column up to a comfortable measure.
    /// </summary>
    private void SyncPlayerControls()
    {
        if (VideoBox.Visibility == Visibility.Visible && VideoBox.Width > 1)
        {
            PlayerControls.HorizontalAlignment = HorizontalAlignment.Center;
            PlayerControls.Width = Math.Clamp(VideoBox.Width, 260, 880);
            FitMetadata();
            return;
        }

        var coverW = CoverBox.Visibility == Visibility.Visible ? CoverBox.ActualWidth : 0;
        if (coverW > 1)
        {
            PlayerControls.HorizontalAlignment = HorizontalAlignment.Center;
            PlayerControls.Width = Math.Clamp(coverW, 220, 460);
            FitMetadata();
            return;
        }

        var panelW = PlayerPanel.ActualWidth;
        PlayerControls.HorizontalAlignment = HorizontalAlignment.Center;
        PlayerControls.Width = panelW > 1 ? Math.Min(520, panelW) : double.NaN;
        FitMetadata();
    }

    /// <summary>
    /// Keeps the full song and artist names readable inside the controls column (which
    /// follows the artwork's width) without spilling past its edges: a long name steps
    /// down from its display size just enough to fit instead of ending in an ellipsis.
    /// The artist shares its row with the like and more buttons.
    /// </summary>
    private void FitMetadata()
    {
        if (TitleText is null || ArtistText is null)
        {
            return;
        }

        var host = PlayerControls.Width;
        if (double.IsNaN(host) || host <= 1)
        {
            var panelW = PlayerPanel.ActualWidth;
            if (panelW <= 1)
            {
                return;
            }

            host = Math.Min(520, panelW);
        }

        // The compact cover (64px + its 12px gap) only appears when the panel replaces
        // the artwork in the narrow layout.
        var reserved = CompactCover.Visibility == Visibility.Visible ? 76 : 0;
        FitFont(TitleText, 28, 16.5, host - reserved - 2);

        // Like + More are 28px each with 4px between them, plus the 4px grid gap.
        FitFont(ArtistText, 15, 9.5, host - reserved - 62);
    }

    private static void FitFont(TextBlock text, double baseSize, double minSize, double available)
    {
        text.FontSize = baseSize;
        text.MinHeight = 0;
        text.TextWrapping = TextWrapping.NoWrap;
        text.MaxLines = 0;
        if (string.IsNullOrEmpty(text.Text) || available <= 24)
        {
            return;
        }

        text.Measure(new Windows.Foundation.Size(double.PositiveInfinity, double.PositiveInfinity));
        var natural = text.DesiredSize.Width;
        if (natural <= 0)
        {
            return;
        }

        // Hold the one-line box at the full-size height: stepping a long name down then
        // never changes the metadata block's height, so the cover row above it (and
        // the width the name was fitted to) stays put instead of chasing the font.
        var lineHeight = text.DesiredSize.Height;
        text.MinHeight = lineHeight;

        if (natural <= available)
        {
            return;
        }

        // Quarter-pixel steps and a little breathing room keep the fitted name clear
        // of the trailing ellipsis, which appears as soon as the text is slightly wide.
        var fitted = Math.Floor(baseSize * (available - 0.5) / natural * 4) / 4;
        if (fitted >= minSize)
        {
            text.FontSize = fitted;
            return;
        }

        // Too long to stay on one line at a readable size: let it take a second line at
        // that size (a full name fits there), then trim. Two lines is a hard bound so an
        // endless title can never keep pushing the cover smaller.
        text.FontSize = minSize;
        text.MinHeight = 0;
        text.TextWrapping = TextWrapping.Wrap;
        text.MaxLines = 2;
    }

    /// <summary>
    /// Where the queue panel lives: in the layout's panel column when the window is wide,
    /// in the cover's place when it is narrow.
    ///
    /// The place is kept as state, not read from the element: an element that is a
    /// content presenter's content has no Parent, so asking the element where it is
    /// answers "nowhere" - which is how the panel used to be left behind in the narrow
    /// host after the window grew again. An element can also only be installed in one
    /// place at a time, so it is released before it is moved.
    /// </summary>
    private void PlaceQueuePanel()
    {
        var want = _wide ? PanelPlace.Layout : PanelPlace.Narrow;
        if (_queuePlace == want)
        {
            return;
        }

        if (_queuePlace == PanelPlace.Narrow)
        {
            NarrowQueueHost.Content = null;
        }
        else
        {
            Layout.Children.Remove(QueuePanel);
        }

        if (want == PanelPlace.Narrow)
        {
            NarrowQueueHost.Content = QueuePanel;
        }
        else
        {
            Layout.Children.Add(QueuePanel);
            Grid.SetRow(QueuePanel, 1);
            Grid.SetColumn(QueuePanel, 1);
        }

        _queuePlace = want;
    }

    /// <summary>The same places for the lyrics panel, with a host of its own so the two
    /// panels never have to trade places: the layout's column, the narrow host, or beside
    /// the picture in the video stage when the window is wide enough.</summary>
    private void PlaceLyricsPanel()
    {
        var want = _stage && _lyricsOpen && _stageRoom
            ? PanelPlace.Stage
            : _wide ? PanelPlace.Layout : PanelPlace.Narrow;
        if (_lyricsPlace == want)
        {
            return;
        }

        switch (_lyricsPlace)
        {
            case PanelPlace.Narrow:
                NarrowLyricsHost.Content = null;
                break;
            case PanelPlace.Stage:
                StageLyricsHost.Children.Remove(LyricsView);
                break;
            default:
                Layout.Children.Remove(LyricsView);
                break;
        }

        switch (want)
        {
            case PanelPlace.Narrow:
                NarrowLyricsHost.Content = LyricsView;
                break;
            case PanelPlace.Stage:
                StageLyricsHost.Children.Add(LyricsView);
                Grid.SetRow(LyricsView, 0);
                Grid.SetColumn(LyricsView, 0);
                break;
            default:
                Layout.Children.Add(LyricsView);
                Grid.SetRow(LyricsView, 1);
                Grid.SetColumn(LyricsView, 1);
                break;
        }

        LyricsView.Padding = want == PanelPlace.Stage
            ? new Thickness(20, 16, 12, 24)
            : new Thickness(8, 16, 0, 24);
        _lyricsPlace = want;
    }

    private void ShowCompactCover(bool show)
    {
        CompactCover.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
        CompactCoverColumn.Width = show ? new GridLength(64) : new GridLength(0);
    }

    private static T? Descendant<T>(DependencyObject root) where T : DependencyObject
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
        {
            var child = VisualTreeHelper.GetChild(root, i);
            if (child is T match) return match;
            if (Descendant<T>(child) is { } deeper) return deeper;
        }

        return null;
    }
}



