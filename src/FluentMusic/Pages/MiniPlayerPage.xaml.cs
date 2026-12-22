using System;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using FluentMusic.Core;
using FluentMusic.Helpers;
using FluentMusic.Interop;
using FluentMusic.Playback;
using FluentMusic.Services;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.UI;

namespace FluentMusic.Pages;

/// <summary>
/// The floating player card: cover, metadata, seek bar, large transport, volume and the
/// queue / output / lyrics row, with the card's own blurred album-art bleed behind it.
/// The lyrics button swaps the whole card to the full-card lyrics view, which uses the
/// same LyricsPanel renderer and timings as Now Playing.
/// </summary>
public sealed partial class MiniPlayerPage : Page
{
    private static readonly Color FallbackAccent = Color.FromArgb(255, 0xFF, 0x7B, 0x93);
    private static readonly Color LikeAccent = Color.FromArgb(255, 0xFF, 0x7B, 0x93);
    private static readonly Color StarWhite = Color.FromArgb(255, 0xF2, 0xF2, 0xEE);

    private bool _attached;
    private bool _suppressVolume = true;
    private bool _suppressSeek = true;
    private bool _seeking;
    private bool _lyricsVisible;
    private bool _lyricsReady;
    private bool _lyricsHasLyrics;
    private LyricsPanel? _lyrics;
    private int _lyricsGeneration;
    private string? _lyricsFor;
    private int _visualGeneration;
    private CancellationTokenSource? _visualCancel;
    private int _outputGeneration;

    /// <summary>Raised when the listener asks for the full window.</summary>
    public event Action? RestoreRequested;

    /// <summary>Raised when the listener asks to minimize the floating card.</summary>
    public event Action? MinimizeRequested;

    /// <summary>Raised when the listener asks for the queue in the full window.</summary>
    public event Action? QueueRequested;

    /// <summary>Raised when a press on the card's background should start a native window drag.</summary>
    public event Action? DragRequested;

    private PlaybackService Playback => PlaybackService.Instance;

    private static VideoPlaybackService Video => VideoPlaybackService.Instance;

    /// <summary>Whether the current song's music video owns the transport and lyrics.</summary>
    private bool VideoIsMedia => VideoSession.IsCurrentSong(Playback.CurrentSong);

    private double CurrentDuration => VideoIsMedia ? Video.Duration : Playback.DurationSeconds;

    private double CurrentPosition => VideoIsMedia ? Video.Position : Playback.PositionSeconds;

    private bool CurrentPlaying => VideoIsMedia ? Video.IsPlaying : Playback.IsPlaying;

    private bool CurrentLoading => VideoIsMedia ? Video.IsLoading || Video.IsBuffering : Playback.IsLoading;

    private bool CurrentMuted => VideoIsMedia ? Video.IsMuted : Playback.IsMuted;

    public MiniPlayerPage()
    {
        InitializeComponent();

        _lyrics = new LyricsPanel(LyricsScroll, LyricsLines, DispatcherQueue, 21, readingAnchor: 0.26, inactiveScale: 0.97);
        _lyrics.PositionSource = () => CurrentPosition;
        _lyrics.Seek = SeekTo;
        LyricsScroll.PointerPressed += (_, _) => _lyrics.UserScrolled = true;
        LyricsScroll.PointerWheelChanged += (_, _) => _lyrics.UserScrolled = true;
        Scrubbing.Attach(SeekSlider, on => _seeking = on, SeekTo, () => VideoIsMedia || Playback.CurrentSong is not null);

        _suppressVolume = true;
        VolumeSlider.Value = App.Volume;
        _suppressVolume = false;
        ApplyAccent(null);
        UpdateVolumeGlyph();
        RefreshOutputName();
        Attach();
        RenderTrack();
        RenderPlayState();
        RenderPosition();

        Loaded += (_, _) =>
        {
            RefreshOutputName();
            RenderPosition();
        };
        ActualThemeChanged += (_, _) => RenderLike();
    }

    private void Attach()
    {
        if (_attached)
        {
            return;
        }

        _attached = true;
        Playback.TrackChanged += OnTrackChanged;
        Playback.QueueChanged += OnQueueChanged;
        Playback.PlayStateChanged += OnPlayStateChanged;
        Playback.PositionTick += OnPositionTick;
        Video.Changed += OnVideoChanged;
        Video.Tick += OnVideoTick;
        App.Library.Changed += OnLibraryChanged;
        App.Settings.Changed += OnSettingsChanged;
        Unloaded += OnUnloaded;
    }

    /// <summary>Stop listening: the window is closing, and the events outlive it.</summary>
    public void Detach()
    {
        if (!_attached)
        {
            return;
        }

        _attached = false;
        Playback.TrackChanged -= OnTrackChanged;
        Playback.QueueChanged -= OnQueueChanged;
        Playback.PlayStateChanged -= OnPlayStateChanged;
        Playback.PositionTick -= OnPositionTick;
        Video.Changed -= OnVideoChanged;
        Video.Tick -= OnVideoTick;
        App.Library.Changed -= OnLibraryChanged;
        App.Settings.Changed -= OnSettingsChanged;
        Unloaded -= OnUnloaded;
        _visualCancel?.Cancel();
        _visualCancel?.Dispose();
        _visualCancel = null;
        _lyrics?.Dispose();
    }

    private void OnUnloaded(object sender, RoutedEventArgs e) => Detach();

    private void OnTrackChanged() => RenderTrack();

    private void OnQueueChanged() => RenderTrack();

    private void OnPlayStateChanged() => RenderPlayState();

    private void OnPositionTick() => RenderPosition();

    private void OnVideoChanged()
    {
        VideoSession.Prune();
        RenderPlayState();
        RenderPosition();
        SyncVolume();
        UpdateVolumeGlyph();
    }

    private void OnVideoTick() => RenderPosition();

    private void OnLibraryChanged() => DispatcherQueue.TryEnqueue(RenderLike);

    private void OnSettingsChanged(Settings settings) => DispatcherQueue.TryEnqueue(() =>
    {
        SyncVolume();
        RefreshOutputName();
    });

    // MARK: visuals (blurred album art bleed and cover accent)

    private void LoadVisuals(Song? song)
    {
        var generation = ++_visualGeneration;
        _visualCancel?.Cancel();
        _visualCancel?.Dispose();
        _visualCancel = null;

        if (song?.Artwork is null)
        {
            BackdropImage.Source = null;
            ApplyAccent(null);
            return;
        }

        var cancel = _visualCancel = new CancellationTokenSource();
        _ = LoadVisualsAsync(song, generation, cancel.Token);
    }

    private async Task LoadVisualsAsync(Song song, int generation, CancellationToken token)
    {
        try
        {
            var blurred = await ArtBlur.BlurredAsync(song.Artwork, token);
            if (!token.IsCancellationRequested && generation == _visualGeneration)
            {
                DispatcherQueue.TryEnqueue(() =>
                {
                    if (generation == _visualGeneration)
                    {
                        BackdropImage.Source = blurred;
                    }
                });
            }
        }
        catch (Exception)
        {
            // No blurred bleed: the dark card and palette glow still carry the surface.
        }

        try
        {
            var accent = await ArtAccent.FromAsync(song.Artwork);
            if (!token.IsCancellationRequested && generation == _visualGeneration)
            {
                DispatcherQueue.TryEnqueue(() =>
                {
                    if (generation == _visualGeneration)
                    {
                        ApplyAccent(accent);
                    }
                });
            }
        }
        catch (Exception)
        {
            // The fallback accent stays.
        }
    }

    private void ApplyAccent(Color? color)
    {
        var accent = color ?? FallbackAccent;
        // Lift a very dark cover colour a little so the bar and glow stay readable.
        var luminance = (0.2126 * accent.R + 0.7152 * accent.G + 0.0722 * accent.B) / 255.0;
        if (luminance < 0.35)
        {
            accent = Color.FromArgb(
                255,
                (byte)Math.Min(255, accent.R + (255 - accent.R) * 0.35),
                (byte)Math.Min(255, accent.G + (255 - accent.G) * 0.35),
                (byte)Math.Min(255, accent.B + (255 - accent.B) * 0.35));
        }

        SeekFill.Background = new SolidColorBrush(accent);
        SetGlow(PlayerGlow, accent, 0x99, 0x4D);
        SetGlow(LyricsGlow, accent, 0xB3, 0x59);
    }

    private static void SetGlow(Ellipse ellipse, Color color, byte coreAlpha, byte midAlpha)
    {
        if (ellipse.Fill is RadialGradientBrush brush && brush.GradientStops.Count >= 3)
        {
            brush.GradientStops[0].Color = Color.FromArgb(coreAlpha, color.R, color.G, color.B);
            brush.GradientStops[1].Color = Color.FromArgb(midAlpha, color.R, color.G, color.B);
            brush.GradientStops[2].Color = Color.FromArgb(0, color.R, color.G, color.B);
        }
    }

    // MARK: volume and output

    /// <summary>Follows volume changes made elsewhere (the player bar, Now Playing).</summary>
    private void SyncVolume()
    {
        if (Math.Abs(VolumeSlider.Value - App.Volume) < 0.01)
        {
            return;
        }

        _suppressVolume = true;
        VolumeSlider.Value = App.Volume;
        _suppressVolume = false;
        UpdateVolumeGlyph();
    }

    private void OnVolumeChanged(object sender, RangeBaseValueChangedEventArgs e)
    {
        if (_suppressVolume)
        {
            return;
        }

        Playback.SetVolumePercent(e.NewValue);
        Video.SetVolume(e.NewValue);
        App.SetVolume(e.NewValue);
        UpdateVolumeGlyph();
    }

    private void UpdateVolumeGlyph()
    {
        var muted = CurrentMuted;
        var silent = muted || VolumeSlider.Value <= 0.5;
        VolumeLowIcon.Visibility = silent ? Visibility.Collapsed : Visibility.Visible;
        MuteIcon.Visibility = silent ? Visibility.Visible : Visibility.Collapsed;
        var label = muted ? "Unmute" : "Mute";
        ToolTipService.SetToolTip(MuteButton, label);
        AutomationProperties.SetName(MuteButton, label);
    }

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

        UpdateVolumeGlyph();
    }

    private void RefreshOutputName()
    {
        var generation = ++_outputGeneration;
        var selected = Playback.AudioDeviceId;
        _ = RefreshOutputNameAsync(generation, selected);
    }

    private async Task RefreshOutputNameAsync(int generation, string? selected)
    {
        string? name = null;
        try
        {
            name = await AudioOutputs.CurrentNameAsync(selected);
        }
        catch (Exception)
        {
            // Keep the generic label.
        }

        if (generation != _outputGeneration)
        {
            return;
        }

        DispatcherQueue.TryEnqueue(() =>
        {
            if (generation == _outputGeneration)
            {
                var full = string.IsNullOrWhiteSpace(name) ? "Speakers" : name!;
                OutputName.Text = ShortOutputName(full);
                ToolTipService.SetToolTip(OutputButton, full);
                AutomationProperties.SetName(OutputButton, full);
            }
        });
    }

    /// <summary>The device's short name: "Speakers (High Definition Audio Device)" reads
    /// as "Speakers" on the narrow card; the full name stays on the button's tooltip.</summary>
    private static string ShortOutputName(string name)
    {
        var trimmed = name.Trim();
        var parenthesis = trimmed.IndexOf(" (", StringComparison.Ordinal);
        if (parenthesis > 0)
        {
            var head = trimmed[..parenthesis].Trim();
            if (head.Length > 0)
            {
                return head;
            }
        }

        return trimmed;
    }

    private void OnOutputClick(object sender, RoutedEventArgs e)
    {
        AudioOutputMenu.Show(OutputButton);
        RefreshOutputName();
    }

    // MARK: track, state and position

    private void RenderTrack()
    {
        var song = Playback.CurrentSong;
        TitleText.Text = song?.Title ?? "Nothing playing";
        ArtistText.Text = song?.ArtistLine ?? "";
        LyricsTitle.Text = song?.Title ?? "Nothing playing";
        LyricsArtist.Text = song?.ArtistLine ?? "";
        Art.SetSource(CoverImage, song?.Artwork);
        Art.SetSource(LyricsCover, song?.Artwork);
        CoverGlyph.Visibility = song?.Artwork is null ? Visibility.Visible : Visibility.Collapsed;
        LikeButton.Visibility = song is null ? Visibility.Collapsed : Visibility.Visible;

        PreviousButton.IsEnabled = song is not null;
        PlayButton.IsEnabled = song is not null;
        NextButton.IsEnabled = Playback.CanNext;
        LyricsPreviousButton.IsEnabled = song is not null;
        LyricsPlayButton.IsEnabled = song is not null;
        LyricsNextButton.IsEnabled = Playback.CanNext;
        LyricsButton.IsEnabled = song is not null;
        QueueButton.IsEnabled = song is not null;
        MoreButton.IsEnabled = song is not null;

        RenderLike();
        RenderPosition();
        LoadVisuals(song);
        LoadLyrics(song);
    }

    private void RenderPlayState()
    {
        var playing = CurrentPlaying;
        var loading = CurrentLoading;
        PauseGlyph.Visibility = playing && !loading ? Visibility.Visible : Visibility.Collapsed;
        PlayGlyph.Visibility = !playing && !loading ? Visibility.Visible : Visibility.Collapsed;
        LoadingRing.IsActive = loading;
        LoadingRing.Visibility = loading ? Visibility.Visible : Visibility.Collapsed;
        ToolTipService.SetToolTip(PlayButton, playing ? "Pause" : "Play");
        AutomationProperties.SetName(PlayButton, playing ? "Pause" : "Play");
        PlayButton.IsEnabled = Playback.CurrentSong is not null;
        NextButton.IsEnabled = Playback.CanNext;

        LyricsPauseGlyph.Visibility = playing && !loading ? Visibility.Visible : Visibility.Collapsed;
        LyricsPlayGlyph.Visibility = !playing && !loading ? Visibility.Visible : Visibility.Collapsed;
        LyricsLoadingRing.IsActive = loading;
        LyricsLoadingRing.Visibility = loading ? Visibility.Visible : Visibility.Collapsed;
        ToolTipService.SetToolTip(LyricsPlayButton, playing ? "Pause" : "Play");
        AutomationProperties.SetName(LyricsPlayButton, playing ? "Pause" : "Play");
        LyricsPlayButton.IsEnabled = Playback.CurrentSong is not null;
        LyricsNextButton.IsEnabled = Playback.CanNext;

        if (_lyricsVisible)
        {
            if (playing)
            {
                _lyrics?.Resume();
            }
            else
            {
                _lyrics?.Pause();
            }
        }
    }

    private void RenderPosition()
    {
        var duration = CurrentDuration;
        var position = CurrentPosition;
        if (!_seeking)
        {
            _suppressSeek = true;
            SeekSlider.Maximum = Math.Max(1, duration);
            SeekSlider.Value = Math.Clamp(position, 0, SeekSlider.Maximum);
            _suppressSeek = false;
            UpdateSeekVisual(position, duration);
        }

        SeekSlider.IsEnabled = Playback.CurrentSong is not null && duration > 0;
    }

    private void UpdateSeekVisual(double position, double duration)
    {
        var fraction = duration > 0 ? Math.Clamp(position / duration, 0, 1) : 0;
        SeekFill.Width = Math.Max(0, SeekTrack.ActualWidth * fraction);
        ElapsedText.Text = duration > 0 ? FormatTime(position) : "";
        RemainingText.Text = duration > 0 ? "-" + FormatTime(Math.Max(0, duration - position)) : "";
    }

    private void OnSeekTrackSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (_seeking)
        {
            UpdateSeekVisual(SeekSlider.Value, CurrentDuration);
        }
        else
        {
            RenderPosition();
        }
    }

    private void OnSeekValueChanged(object sender, RangeBaseValueChangedEventArgs e)
    {
        if (_suppressSeek || !_seeking)
        {
            return;
        }

        UpdateSeekVisual(e.NewValue, CurrentDuration);
    }

    private void RenderLike()
    {
        var liked = Playback.CurrentSong is { } song && App.Library.IsLiked(song);
        StarPath.Stroke = new SolidColorBrush(liked ? LikeAccent : StarWhite);
        StarPath.Fill = liked ? new SolidColorBrush(LikeAccent) : new SolidColorBrush(Colors.Transparent);
        var label = liked ? "Remove from Liked" : "Add to Liked";
        ToolTipService.SetToolTip(LikeButton, label);
        AutomationProperties.SetName(LikeButton, label);
    }

    // MARK: lyrics

    private async void LoadLyrics(Song? song)
    {
        var id = song?.Id;
        if (id == _lyricsFor && _lyricsReady)
        {
            return;
        }

        var generation = ++_lyricsGeneration;
        _lyricsFor = id;
        _lyricsReady = false;
        _lyricsHasLyrics = false;
        _lyrics?.Pause();
        _lyrics?.Load(null);
        if (_lyricsVisible)
        {
            LyricsScroll.Visibility = Visibility.Collapsed;
            LyricsEmpty.Visibility = song is null ? Visibility.Collapsed : Visibility.Visible;
            LyricsEmpty.Text = "Looking for lyrics\u2026";
        }

        if (song is null)
        {
            return;
        }

        Lyrics? lyrics = null;
        try
        {
            lyrics = await LyricsService.For(song);
        }
        catch (Exception)
        {
            // A failed provider leaves the placeholder; the next track tries again.
        }

        if (generation != _lyricsGeneration)
        {
            return;
        }

        DispatcherQueue.TryEnqueue(() =>
        {
            if (generation != _lyricsGeneration)
            {
                return;
            }

            _lyricsReady = true;
            _lyricsHasLyrics = lyrics is not null;
            _lyrics?.Load(lyrics);
            _lyrics?.Offset = App.Library.LyricsOffset(song.Id);
            if (!_lyricsVisible)
            {
                return;
            }

            LyricsEmpty.Visibility = lyrics is null ? Visibility.Visible : Visibility.Collapsed;
            LyricsScroll.Visibility = lyrics is null ? Visibility.Collapsed : Visibility.Visible;
            if (lyrics is null)
            {
                LyricsEmpty.Text = "No lyrics for this song.";
                return;
            }

            _lyrics?.SetPosition(CurrentPosition);
            _lyrics?.Follow();
            if (CurrentPlaying)
            {
                _lyrics?.PlayEntrance();
            }
            else
            {
                _lyrics?.Pause();
            }
        });
    }

    private void OnLyricsClick(object sender, RoutedEventArgs e) => ShowLyricsView(LyricsButton.IsChecked == true);

    private void ShowLyricsView(bool show)
    {
        _lyricsVisible = show;
        PlayerView.Visibility = show ? Visibility.Collapsed : Visibility.Visible;
        LyricsView.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
        PlayerGlow.Visibility = show ? Visibility.Collapsed : Visibility.Visible;
        LyricsGlow.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
        LyricsButton.IsChecked = show;
        var backLabel = show ? "Back to player" : "Back to FluentMusic";
        ToolTipService.SetToolTip(BackButton, backLabel);
        AutomationProperties.SetName(BackButton, backLabel);

        if (!show)
        {
            _lyrics?.Pause();
            return;
        }

        if (!_lyricsReady)
        {
            LyricsScroll.Visibility = Visibility.Collapsed;
            LyricsEmpty.Visibility = Playback.CurrentSong is null ? Visibility.Collapsed : Visibility.Visible;
            LyricsEmpty.Text = "Looking for lyrics\u2026";
            return;
        }

        if (!_lyricsHasLyrics)
        {
            LyricsScroll.Visibility = Visibility.Collapsed;
            LyricsEmpty.Visibility = Playback.CurrentSong is null ? Visibility.Collapsed : Visibility.Visible;
            LyricsEmpty.Text = "No lyrics for this song.";
            return;
        }

        LyricsEmpty.Visibility = Visibility.Collapsed;
        LyricsScroll.Visibility = Visibility.Visible;
        _lyrics?.Offset = Playback.CurrentSong is { } song ? App.Library.LyricsOffset(song.Id) : 0;
        _lyrics?.SetPosition(CurrentPosition);
        _lyrics?.Follow();
        if (CurrentPlaying)
        {
            _lyrics?.PlayEntrance();
        }
        else
        {
            _lyrics?.Pause();
        }
    }

    // MARK: actions

    private void SeekTo(double seconds)
    {
        if (VideoIsMedia)
        {
            Video.Seek(seconds);
        }
        else
        {
            Playback.SeekSeconds(seconds);
        }
    }

    private void OnPreviousClick(object sender, RoutedEventArgs e)
    {
        VideoSession.Stop(resumeMusic: true);
        _ = Playback.PreviousAsync();
    }

    private void OnPlayClick(object sender, RoutedEventArgs e)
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

    private void OnNextClick(object sender, RoutedEventArgs e)
    {
        VideoSession.Stop(resumeMusic: false);
        _ = Playback.NextAsync();
    }

    private void OnLikeClick(object sender, RoutedEventArgs e)
    {
        if (Playback.CurrentSong is { } song)
        {
            App.Library.ToggleLike(song);
        }
    }

    private void OnMoreClick(object sender, RoutedEventArgs e)
    {
        if (Playback.CurrentSong is not { } song)
        {
            return;
        }

        var menu = SongMenu.Build(song, [.. Playback.Queue.Items.Select(i => i.Song)]);
        menu.ShowAt(MoreButton);
    }

    private void OnQueueClick(object sender, RoutedEventArgs e)
    {
        var menu = new MenuFlyout();
        if (Playback.Queue.Current is { } current)
        {
            menu.Items.Add(new MenuFlyoutItem
            {
                Text = $"Now playing: {current.Song.Title}",
                IsEnabled = false,
                Icon = new FontIcon { FontFamily = App.IconFont, Glyph = "\uF5B0" },
            });
        }

        var upcoming = Playback.Queue.Upcoming;
        if (upcoming.Count > 0)
        {
            menu.Items.Add(new MenuFlyoutSeparator());
            foreach (var item in upcoming.Take(12))
            {
                var artist = item.Song.ArtistLine;
                var entry = new MenuFlyoutItem
                {
                    Text = string.IsNullOrWhiteSpace(artist) ? item.Song.Title : $"{item.Song.Title} — {artist}",
                    Icon = new FontIcon { FontFamily = App.IconFont, Glyph = "\uE8FD" },
                };
                var id = item.Id;
                entry.Click += (_, _) => _ = Playback.JumpAsync(id);
                menu.Items.Add(entry);
            }

            if (upcoming.Count > 12)
            {
                menu.Items.Add(new MenuFlyoutItem
                {
                    Text = $"+ {upcoming.Count - 12} more in the queue",
                    IsEnabled = false,
                });
            }
        }
        else
        {
            menu.Items.Add(new MenuFlyoutSeparator());
            menu.Items.Add(new MenuFlyoutItem { Text = "Nothing else is queued", IsEnabled = false });
        }

        menu.Items.Add(new MenuFlyoutSeparator());
        var open = new MenuFlyoutItem
        {
            Text = "Open queue in Now Playing",
            Icon = new FontIcon { FontFamily = App.IconFont, Glyph = "\uE8A7" },
        };
        open.Click += (_, _) => QueueRequested?.Invoke();
        menu.Items.Add(open);
        menu.ShowAt(QueueButton);
    }

    private void OnBackClick(object sender, RoutedEventArgs e)
    {
        if (_lyricsVisible)
        {
            ShowLyricsView(false);
            return;
        }

        RestoreRequested?.Invoke();
    }

    private void OnMinimizeClick(object sender, RoutedEventArgs e) => MinimizeRequested?.Invoke();

    private void OnRootPointerPressed(object sender, PointerRoutedEventArgs e)
    {
        if (!e.GetCurrentPoint(Root).Properties.IsLeftButtonPressed)
        {
            return;
        }

        if (e.OriginalSource is DependencyObject source && IsInteractive(source))
        {
            return;
        }

        DragRequested?.Invoke();
    }

    private bool IsInteractive(DependencyObject? node)
    {
        for (var current = node; current is not null; current = VisualTreeHelper.GetParent(current))
        {
            if (current is ButtonBase or Slider or ScrollViewer or Thumb)
            {
                return true;
            }

            if (ReferenceEquals(current, Root))
            {
                break;
            }
        }

        return false;
    }

    private static string FormatTime(double seconds)
    {
        var total = (long)Math.Round(Math.Max(0, seconds));
        var hours = total / 3600;
        var minutes = total % 3600 / 60;
        var secs = total % 60;
        return hours > 0 ? $"{hours}:{minutes:D2}:{secs:D2}" : $"{minutes}:{secs:D2}";
    }
}
