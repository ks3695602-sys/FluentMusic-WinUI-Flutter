using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Numerics;
using System.Text.Json;
using System.Threading.Tasks;
using FluentMusic.Core;
using FluentMusic.Helpers;
using FluentMusic.Playback;
using FluentMusic.Services;
using Microsoft.UI.Composition;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Hosting;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Navigation;

namespace FluentMusic.Pages;

/// <summary>
/// Home, ported from the iOS/Mac HomeModel: the listener's own page first.
/// Play Again (the songs they just played, then radios of their top artists woven by
/// Taste) beside Top Picks for You (songs like the last one played), then Recently
/// played, Your top artists, Charts, and YouTube Music's own shelves below. Someone
/// new gets trending songs in both places ("Start Here"). The last Home is a snapshot
/// on F:, shown at once on a cold start and refreshed in place; one under half an hour
/// old is not refetched.
/// </summary>
public sealed partial class HomePage : Page
{
    private sealed record Mix(string[] Artists, Song[] Songs, bool IsPersonal);

    private sealed record Saved(
        Mix? Mix, Song[] Picks, bool PicksPersonal, PlaylistSummary[] Charts, Song[] Trending,
        Shelf[] YouTube, Dictionary<string, Artwork> ArtistPhotos, DateTimeOffset LoadedAt)
    {
        /// <summary>The three artist photos on the artist-station poster (Pritam and two similar
        /// artists); empty on snapshots written before the poster had photos.</summary>
        public Artwork?[] StationPhotos { get; init; } = [];
    }

    private static string SnapshotPath => Path.Combine(FluentMusic.Services.Profiles.ActiveFolder, "home-snapshot.json");
    private static readonly JsonSerializerOptions SnapshotJson = new() { PropertyNameCaseInsensitive = true };

    /// <summary>Artists whose YouTube channel avatar is a promo/compilation logo rather than the
    /// artist; the artist row uses their music's artwork instead.</summary>
    private static readonly HashSet<string> KnownChannelLogos = new(StringComparer.OrdinalIgnoreCase) { "Mithoon" };

    private Saved? _state;
    private bool _loading;
    private Mix? _mix;
    private Song[] _picks = [];
    private FeaturedTile[] _featuredItems = [];
    private Song[] _carouselSongs = [];
    private bool _backfillingPhotos;
    private bool _photosTried;

    public HomePage()
    {
        InitializeComponent();
        ShowFeatured([]);
        MoodRow.ItemsSource = MoodChips.All;
    }

    protected override void OnNavigatedTo(NavigationEventArgs args)
    {
        base.OnNavigatedTo(args);
        Greeting.Text = DateTime.Now.Hour switch
        {
            >= 5 and < 12 => "Good morning",
            >= 12 and < 17 => "Good afternoon",
            >= 17 and < 22 => "Good evening",
            _ => "Up late",
        };

        _state ??= ReadSnapshot();
        if (_state is not null)
        {
            Show(_state);
            // A snapshot from before the artist photos (or with only wide channel banners) fills
            // them in quietly while the page is already on screen.
            if (!_photosTried && NeedsPhotos(_state))
            {
                _photosTried = true;
                _ = BackfillPhotosAsync(_state);
            }
        }

        var fresh = _state is { } s && DateTimeOffset.Now - s.LoadedAt < TimeSpan.FromMinutes(30);
        if (!fresh)
        {
            _ = RefreshAsync();
        }
    }

    private void OnRefreshClick(object sender, RoutedEventArgs e)
    {
        EngineHost.Music.ClearPageCache();
        _ = RefreshAsync();
    }

    private async Task RefreshAsync()
    {
        if (_loading)
        {
            return;
        }

        _loading = true;
        RefreshButton.IsEnabled = false;
        var hadContent = _state is not null;
        Error.Visibility = Visibility.Collapsed;
        if (!hadContent)
        {
            SkeletonHost.Content = Skeletons.Shelves(2);
        }

        var music = EngineHost.Music;
        var library = App.Library;
        var recent = library.Recent;
        var taste = Taste.From(library);
        try
        {
            var explore = Try(music.ExploreAsync());
            var home = Try(music.HomeAsync());
            var charts = Try(music.ChartPlaylistsAsync());
            var picks = QuickPicksAsync(recent);
            await Task.WhenAll(explore, home, charts, picks);
            if (explore.Result is null && home.Result is null && picks.Result.Length == 0)
            {
                throw MusicException.Network("home");
            }

            var trending = Trending(explore.Result);
            var youtube = (home.Result?.Shelves ?? []).Concat(
                (explore.Result?.Shelves ?? []).Where(s => s.Title != "Trending")).ToArray();
            var personal = picks.Result.Length > 0;
            var state = new Saved(_state?.Mix, personal ? picks.Result : trending, personal, charts.Result ?? [],
                trending, DedupeShelves(youtube), _state?.ArtistPhotos ?? [], DateTimeOffset.Now)
            {
                StationPhotos = _state?.StationPhotos ?? [],
            };
            if (state.Mix is null && taste.IsEmpty && trending.Length > 0)
            {
                state = state with { Mix = StartHere(trending) };
            }

            _state = state;
            Show(state);
            ClearSkeletons();

            // The mix, the artist photos and the station poster come after the page is up.
            var mix = await BuildMixAsync(taste, recent);
            var photos = await ArtistPhotosAsync(state.ArtistPhotos);
            var stationPhotos = await StationPhotosAsync(photos);
            _photosTried = true;
            _state = _state with
            {
                Mix = mix ?? _state.Mix ?? (trending.Length > 0 ? StartHere(trending) : null),
                ArtistPhotos = photos,
                StationPhotos = stationPhotos,
            };
            Show(_state);
            WriteSnapshot(_state);
        }
        catch (Exception error)
        {
            if (hadContent)
            {
                App.Shell?.Note($"Home didn't refresh. {Errors.Describe(error)}");
            }
            else
            {
                Error.ShowError(error, () => _ = RefreshAsync());
            }
        }
        finally
        {
            ClearSkeletons();
            RefreshButton.IsEnabled = true;
            _loading = false;
        }
    }

    private void ClearSkeletons()
    {
        SkeletonHost.Content = null;
    }

    private static async Task<T?> Try<T>(Task<T> task) where T : class
    {
        try
        {
            return await task;
        }
        catch (MusicException)
        {
            return null;
        }
    }

    // MARK: building

    /// <summary>Songs like the last one played; with no history yet, nothing (trending fills in).</summary>
    private static async Task<Song[]> QuickPicksAsync(Song[] recent)
    {
        if (recent.Length == 0)
        {
            return [];
        }

        try
        {
            var radio = await EngineHost.Music.RadioAsync(recent[0].Id);
            // What the listener asked to hear less of stays out of everything Home suggests.
            return [.. App.Library.Offerable(radio.Songs.Where(s => s.Id != recent[0].Id)).Take(20)];
        }
        catch (MusicException)
        {
            return [];
        }
    }

    /// <summary>Play Again: what the listener just played, then a radio from each top
    /// artist's favourite song woven in behind it, so the card restarts the evening and
    /// carries on from there.</summary>
    private static async Task<Mix?> BuildMixAsync(Taste taste, Song[] recent)
    {
        Song[][] radios = [];
        if (!taste.IsEmpty)
        {
            radios = await Task.WhenAll(taste.Seeds.Select(async seed =>
            {
                try
                {
                    return (await EngineHost.Music.RadioAsync(seed.Id)).Songs;
                }
                catch (MusicException)
                {
                    return Array.Empty<Song>();
                }
            }));
        }

        var skip = taste.Seeds.Select(s => s.Id).Concat(recent.Take(10).Select(s => s.Id));
        var woven = App.Library.Offerable(Taste.Weave(radios, skip));
        var lead = App.Library.Offerable(recent.Take(10));
        var seen = new HashSet<string>(lead.Select(s => s.Id));
        var songs = lead.Concat(woven.Where(s => seen.Add(s.Id))).ToArray();
        if (songs.Length == 0)
        {
            return null;
        }

        IEnumerable<string> artistSource = taste.Artists.Length > 0
            ? taste.Artists
            : recent.Select(Taste.LeadArtist);
        var artists = artistSource
            .Where(name => !string.IsNullOrWhiteSpace(name))
            .Distinct()
            .Take(3)
            .ToArray();
        return new Mix(artists, songs, true);
    }

    private static Mix StartHere(Song[] trending) =>
        new([.. trending.Select(Taste.LeadArtist).Distinct().Order().Take(3)], trending, false);

    private static Song[] Trending(ShelfPage? explore) =>
        App.Library.Offerable(explore?.Shelves.FirstOrDefault(s => s.Title == "Trending")?.Items
            .OfType<MusicItem.SongRecord>().Select(s => s.Value) ?? []);

    private static Shelf[] DedupeShelves(Shelf[] shelves)
    {
        var seen = new HashSet<string>();
        return [.. shelves.Where(s => seen.Add(s.Title))];
    }

    /// <summary>The listener's most-played artists that can be opened, strongest first.</summary>
    private static ArtistRef[] TopArtists(int limit = 10)
    {
        var library = App.Library;
        var refs = new Dictionary<string, ArtistRef>();
        foreach (var stats in library.SongStats.Values)
        {
            if (stats.Song.Artists.FirstOrDefault() is { Id: not null } artist) refs[artist.Name] = artist;
        }

        return [.. Taste.From(library, maxSeeds: 0).Artists.Where(refs.ContainsKey).Select(n => refs[n]).Take(limit)];
    }

    private static async Task<Dictionary<string, Artwork>> ArtistPhotosAsync(Dictionary<string, Artwork> known)
    {
        var photos = new Dictionary<string, Artwork>(known);
        var wanted = TopArtists()
            .Where(a => a.Id is not null)
            .Select(a => (a.Id!, a.Name))
            .ToArray();
        var found = await Task.WhenAll(wanted.Select(async artist =>
        {
            var current = known.GetValueOrDefault(artist.Item1);
            // Square art is already an artist avatar; a wide one is a channel banner and is
            // replaced when search knows the artist.
            if (current is { IsLandscape: false })
            {
                return (artist.Item1, (Artwork?)current);
            }

            var art = await ArtistPhotoAsync(artist.Item2);
            return (artist.Item1, art ?? current);
        }));
        foreach (var (id, art) in found)
        {
            if (art is not null) photos[id] = art;
        }

        return photos;
    }

    /// <summary>The artist's square avatar from search. The artist page only offers a wide
    /// channel banner, which is missing for some artists and belongs to an unrelated channel for
    /// others, so search is the reliable source.</summary>
    private static async Task<Artwork?> ArtistPhotoAsync(string name)
    {
        try
        {
            var results = await EngineHost.Music.SearchAsync(name, SearchFilter.Artists);
            var exact = results.Artists.FirstOrDefault(a =>
                string.Equals(a.Name, name, StringComparison.OrdinalIgnoreCase) && a.Artwork is not null);
            var loose = exact ?? results.Artists.FirstOrDefault(a => a.Artwork is not null
                && (a.Name.Contains(name, StringComparison.OrdinalIgnoreCase)
                    || name.Contains(a.Name, StringComparison.OrdinalIgnoreCase)));
            return loose?.Artwork;
        }
        catch (MusicException)
        {
            return null;
        }
    }

    private static bool NeedsPhotos(Saved state)
    {
        if (state.StationPhotos is null || state.StationPhotos.Length < 3) return true;
        return TopArtists().Any(a => a.Id is not null && state.ArtistPhotos.GetValueOrDefault(a.Id) is not { IsLandscape: false });
    }

    /// <summary>Fetches the missing artist avatars and the station poster photos for a snapshot
    /// shown from disk, then redraws and stores the result.</summary>
    private async Task BackfillPhotosAsync(Saved state)
    {
        if (_backfillingPhotos || _loading) return;
        _backfillingPhotos = true;
        try
        {
            var photos = await ArtistPhotosAsync(state.ArtistPhotos);
            var station = await StationPhotosAsync(photos);
            if (!ReferenceEquals(_state, state)) return;
            _state = _state with { ArtistPhotos = photos, StationPhotos = station };
            Show(_state);
            WriteSnapshot(_state);
        }
        catch (Exception)
        {
            // The page already shows the fallback photos; a later refresh tries again.
        }
        finally
        {
            _backfillingPhotos = false;
        }
    }

    /// <summary>The artist-station poster's three round photos: Pritam in the large circle, then
    /// two similar artists; anything missing falls back to the listener's artist photos.</summary>
    private static async Task<Artwork?[]> StationPhotosAsync(Dictionary<string, Artwork> known)
    {
        var photos = new Artwork?[3];
        try
        {
            var results = await EngineHost.Music.SearchAsync("Pritam", SearchFilter.Artists);
            var pritam = results.Artists.FirstOrDefault(a =>
                    a.Name.Contains("Pritam", StringComparison.OrdinalIgnoreCase) && a.Artwork is not null)
                ?? results.Artists.FirstOrDefault(a => a.Artwork is not null);
            if (pritam is not null)
            {
                photos[0] = pritam.Artwork;
                try
                {
                    var page = await EngineHost.Music.ArtistAsync(pritam.Id);
                    var similar = page.Similar.Where(s => s.Artwork is not null).Select(s => s.Artwork!).Take(2).ToArray();
                    for (var i = 0; i < similar.Length; i++) photos[i + 1] = similar[i];
                }
                catch (MusicException)
                {
                    // similar artists come from the listener's own artist photos below
                }
            }
        }
        catch (MusicException)
        {
            // the search is unavailable; fall back to known photos
        }

        var fallback = known.Values.Where(a => a is not null).Distinct().ToArray();
        foreach (var art in fallback)
        {
            if (photos.All(p => p is not null)) break;
            var slot = Array.FindIndex(photos, p => p is null);
            if (slot >= 0 && !photos.Contains(art)) photos[slot] = art;
        }

        return photos;
    }

    private static Dictionary<string, Artwork> SongArtByArtist()
    {
        var art = new Dictionary<string, Artwork>();
        foreach (var stats in App.Library.SongStats.Values.OrderByDescending(s => s.Plays))
        {
            if (stats.Song.Artwork is not { } artwork) continue;
            foreach (var artist in stats.Song.Artists)
            {
                if (artist.Id is not null) art.TryAdd(artist.Name, artwork);
            }
        }

        return art;
    }

    /// <summary>Puts the three artist photos on the station poster; any slot left empty borrows
    /// from the artist rows so the poster's circles are never blank.</summary>
    private static void ApplyStationPhotos(Saved state, Dictionary<string, Artwork> songArt)
    {
        if (FeaturedCards.ById("pritam-station") is not { } card) return;
        var slots = state.StationPhotos ?? [];
        var fallback = state.ArtistPhotos.Values.Concat(songArt.Values).Distinct().ToArray();
        var used = new HashSet<Artwork>();
        Artwork? Pick(int index)
        {
            if (index < slots.Length && slots[index] is { } saved && used.Add(saved)) return saved;
            foreach (var art in fallback)
            {
                if (used.Add(art)) return art;
            }

            return index < slots.Length ? slots[index] : null;
        }

        card.SetPhotos(Pick(0), Pick(1), Pick(2));
    }

    // MARK: drawing

    private void Show(Saved state)
    {
        Error.Visibility = Visibility.Collapsed;
        var showGlobal = App.Settings.ShowsGlobalContent;
        var showPicks = state.Picks.Length > 0 && (state.PicksPersonal || showGlobal);
        _mix = state.Mix;
        _picks = showPicks ? state.Picks : [];
        ShowFeatured(_picks);

        var recent = App.Library.Recent;
        RecentShelf.Shelves = recent.Length > 0
            ? new[] { ShelfView.Of("Recently played", recent.Take(12).Select(s => (MusicItem)new MusicItem.SongRecord(s))) }
            : Array.Empty<ShelfView>();
        RecentShelf.Visibility = recent.Length > 0 ? Visibility.Visible : Visibility.Collapsed;

        var shelves = new List<ShelfView>();
        var songArt = SongArtByArtist();
        ApplyStationPhotos(state, songArt);
        // A wide channel banner is only used when nothing else exists: some artists' "photos"
        // are an unrelated channel's artwork. A square search avatar or the artist's own cover
        // is always a better face for the row.
        Artwork? ArtistPhoto(ArtistRef artist)
        {
            var saved = state.ArtistPhotos.GetValueOrDefault(artist.Id!);
            if (saved is { IsLandscape: false } && !KnownChannelLogos.Contains(artist.Name)) return saved;
            return songArt.GetValueOrDefault(artist.Name) ?? saved;
        }
        var yours = TopArtists();
        if (yours.Length >= 3)
        {
            shelves.Add(new ShelfView("Your top artists", "Based on your listening", [.. yours.Select(a => CardItem.From(
                new MusicItem.ArtistRecord(new ArtistSummary(a.Id!, a.Name, null, ArtistPhoto(a)))) with { Subtitle = "" })]));
        }

        if (App.Settings.ShowsGlobalContent && state.Charts.Length > 0)
        {
            shelves.Add(new ShelfView("Charts", "Global and near you", [.. state.Charts.Select(p => CardItem.From(new MusicItem.PlaylistRecord(p)))]));
        }

        var ytShelves = state.YouTube;
        if (!App.Settings.ShowsGlobalContent)
        {
            ytShelves = ytShelves.Where(s => !s.Title.Contains("trend", StringComparison.OrdinalIgnoreCase)
                && !s.Title.Contains("chart", StringComparison.OrdinalIgnoreCase)
                && !s.Title.Contains("global", StringComparison.OrdinalIgnoreCase)).ToArray();
        }
        shelves.AddRange(ytShelves.Select(ShelfView.From));
        Shelves.Shelves = shelves;
    }

    // MARK: featured cards and moods

    /// <summary>Fills the Top Picks row with the editorial cards beside the picked songs; only
    /// replaces the row when its contents change, so a refresh mid-scroll keeps its place.</summary>
    private void ShowFeatured(Song[] picks)
    {
        var songs = picks.Take(14).ToArray();
        var items = FeaturedCards.Mix(songs);
        var same = items.Length == _featuredItems.Length && items.Zip(_featuredItems).All(pair =>
            pair.First.Card?.Id == pair.Second.Card?.Id && pair.First.Song?.Id == pair.Second.Song?.Id);
        _carouselSongs = songs;
        if (same)
        {
            return;
        }

        _featuredItems = items;
        FeaturedRow.ItemsSource = items;
    }

    private void OnFeaturedStepLeft(object sender, RoutedEventArgs e) => StepFeatured(-1);

    private void OnFeaturedStepRight(object sender, RoutedEventArgs e) => StepFeatured(1);

    private void StepFeatured(int direction)
    {
        var step = Math.Max(240, FeaturedScroller.ViewportWidth * 0.8);
        FeaturedScroller.ChangeView(Math.Max(0, FeaturedScroller.HorizontalOffset + direction * step), null, null);
    }

    private void OnFeaturedTapped(object sender, TappedRoutedEventArgs e)
    {
        if (sender is not FrameworkElement { DataContext: FeaturedTile tile })
        {
            return;
        }

        if (tile.Song is { } song)
        {
            var queue = _carouselSongs.Length > 0 ? _carouselSongs : [song];
            _ = RunAsync(() => PlaybackService.Instance.PlayNowAsync(song, queue), song.Title);
        }
        else if (tile.Card is { } card)
        {
            // A card is a door first: New Music opens New releases, Replay opens the
            // history, and the generated mixes open as a mix page. Play/shuffle stay
            // on the right-click menu so a tap never starts sound by surprise.
            _ = RunAsync(() => OpenFeaturedAsync(card), card.Title);
        }
    }

    /// <summary>The page behind an editorial card. New releases is one of Explore's own
    /// mood chips (Browse > New releases), so it is opened with the same Mood object;
    /// the fallback browse id keeps the card working before Explore has answered.</summary>
    private async Task OpenFeaturedAsync(FeaturedCard card)
    {
        switch (card.Action)
        {
            case FeaturedAction.NewMusic:
                if (await FindMoodAsync("New releases", "FEmusic_new_releases") is { } releases)
                {
                    Navigator.Go(typeof(MoodPage), releases);
                    return;
                }
                break;
            case FeaturedAction.Recap:
                Navigator.Go(typeof(HistoryPage));
                return;
            case FeaturedAction.HeavyRotation:
                var top = TopPlayed(50);
                if (top.Length > 0)
                {
                    OpenMix(top);
                    return;
                }
                break;
            case FeaturedAction.EnergyMix:
                if (await FindMoodAsync("Energy", null) is { } energy)
                {
                    Navigator.Go(typeof(MoodPage), energy);
                    return;
                }
                break;
        }

        var songs = await SongsForCardAsync(card);
        if (songs.Length > 0)
        {
            OpenMix(songs);
            return;
        }

        App.Shell?.Note($"{card.Title} is empty right now. Play or like a few songs first.");
    }

    private static async Task<Mood?> FindMoodAsync(string title, string? fallbackBrowseId)
    {
        try
        {
            var explore = await EngineHost.Music.ExploreAsync();
            var match = explore.Moods.FirstOrDefault(m =>
                string.Equals(m.Title, title, StringComparison.OrdinalIgnoreCase) ||
                m.Title.Contains(title, StringComparison.OrdinalIgnoreCase));
            if (match is not null)
            {
                return match;
            }
        }
        catch (Exception)
        {
            // A cold offline start still opens the right page with the fallback id.
        }

        return string.IsNullOrWhiteSpace(fallbackBrowseId) ? null : new Mood(title, fallbackBrowseId, null);
    }

    private static void OpenMix(Song[] songs)
    {
        App.MixSongs = songs;
        Navigator.Go(typeof(SongsPage), "mix");
    }

    private void OnMoodTapped(object sender, TappedRoutedEventArgs e)
    {
        if (sender is FrameworkElement { DataContext: MoodChip mood })
        {
            _ = RunAsync(() => PlayMoodAsync(mood, shuffle: false), mood.Name);
        }
    }

    private void OnFeaturedContextRequested(UIElement sender, ContextRequestedEventArgs args)
    {
        if (sender is not FrameworkElement host)
        {
            return;
        }

        if (host.DataContext is FeaturedTile { Song: { } song })
        {
            var queue = _carouselSongs.Length > 0 ? _carouselSongs : [song];
            ShowMenu(host, args, SongMenu.Build(song, queue));
            return;
        }

        if (host.DataContext is not FeaturedTile { Card: { } card })
        {
            return;
        }

        var menu = new MenuFlyout();
        menu.Items.Add(SongMenu.Item("Play", "\uF5B0", () => _ = RunAsync(() => PlayFeaturedAsync(card, shuffle: false), card.Title)));
        menu.Items.Add(SongMenu.Item("Shuffle play", "\uE8B1", () => _ = RunAsync(() => PlayFeaturedAsync(card, shuffle: true), card.Title)));
        menu.Items.Add(SongMenu.Item("Play next", "\uE893", () => _ = RunAsync(() => PlayNextAsync(SongsForCardAsync(card)), card.Title)));
        menu.Items.Add(SongMenu.Item("Add to queue", "\uE8FD", () => _ = RunAsync(() => QueueAsync(SongsForCardAsync(card)), card.Title)));
        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(SongMenu.Item("Open as mix", "\uE8FD", () => _ = RunAsync(() => OpenMixAsync(SongsForCardAsync(card)), card.Title)));
        ShowMenu(host, args, menu);
    }

    private void OnMoodContextRequested(UIElement sender, ContextRequestedEventArgs args)
    {
        if (sender is not FrameworkElement { DataContext: MoodChip mood } host)
        {
            return;
        }

        var menu = new MenuFlyout();
        menu.Items.Add(SongMenu.Item("Play mood", "\uF5B0", () => _ = RunAsync(() => PlayMoodAsync(mood, shuffle: false), mood.Name)));
        menu.Items.Add(SongMenu.Item("Shuffle mood", "\uE8B1", () => _ = RunAsync(() => PlayMoodAsync(mood, shuffle: true), mood.Name)));
        menu.Items.Add(SongMenu.Item("Play next", "\uE893", () => _ = RunAsync(() => PlayNextAsync(Task.FromResult(MoodSongs(mood))), mood.Name)));
        menu.Items.Add(SongMenu.Item("Add to queue", "\uE8FD", () => _ = RunAsync(() => QueueAsync(Task.FromResult(MoodSongs(mood))), mood.Name)));
        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(SongMenu.Item("Open as mix", "\uE8FD", () => _ = RunAsync(() => OpenMixAsync(Task.FromResult(MoodSongs(mood))), mood.Name)));
        ShowMenu(host, args, menu);
    }

    private static void ShowMenu(FrameworkElement host, ContextRequestedEventArgs args, MenuFlyout menu)
    {
        if (args.TryGetPosition(host, out var position))
        {
            menu.ShowAt(host, position);
        }
        else
        {
            menu.ShowAt(host);
        }

        args.Handled = true;
    }

    private async Task RunAsync(Func<Task> action, string label)
    {
        try
        {
            await action();
        }
        catch (Exception error)
        {
            App.Shell?.Note($"{label} didn't start. {Errors.Describe(error)}");
        }
    }

    private async Task PlayFeaturedAsync(FeaturedCard card, bool shuffle)
    {
        var songs = await SongsForCardAsync(card);
        await PlaySongsAsync(songs, shuffle, card.Title);
    }

    private Task PlayMoodAsync(MoodChip mood, bool shuffle) => PlaySongsAsync(MoodSongs(mood), shuffle, mood.Name);

    private static async Task PlaySongsAsync(Song[] songs, bool shuffle, string label)
    {
        if (songs.Length == 0)
        {
            App.Shell?.Note($"Play or like a few songs first, and {label} will fill up.");
            return;
        }

        if (shuffle)
        {
            await PlaybackService.Instance.ShuffleAsync(songs);
        }
        else
        {
            await PlaybackService.Instance.PlayNowAsync(songs[0], songs);
        }
    }

    private static async Task PlayNextAsync(Task<Song[]> songsTask)
    {
        var songs = await songsTask;
        if (songs.Length > 0) await PlaybackService.Instance.PlayNextAsync(songs[0]);
    }

    private static async Task QueueAsync(Task<Song[]> songsTask)
    {
        var songs = await songsTask;
        if (songs.Length > 0) PlaybackService.Instance.AddToQueue(songs);
    }

    private static async Task OpenMixAsync(Task<Song[]> songsTask)
    {
        var songs = await songsTask;
        if (songs.Length == 0)
        {
            App.Shell?.Note("Play or like a few songs first, then this mix will fill up.");
            return;
        }

        App.MixSongs = songs;
        Navigator.Go(typeof(SongsPage), "mix");
    }

    // MARK: mix sources

    private async Task<Song[]> SongsForCardAsync(FeaturedCard card)
    {
        var library = App.Library;
        var recent = library.Recent;
        var picks = _state?.Picks ?? [];
        var trending = _state?.Trending ?? [];
        Song[] songs;
        switch (card.Action)
        {
            case FeaturedAction.Recap:
            case FeaturedAction.HeavyRotation:
                songs = TopPlayed(40);
                break;
            case FeaturedAction.NewMusic:
                songs = picks.Length > 0 ? picks : trending;
                break;
            case FeaturedAction.Discovery:
                songs = recent.Length > 0 ? await RadioFromAsync(recent[0]) : [];
                if (songs.Length == 0) songs = picks.Length > 0 ? picks : trending;
                break;
            case FeaturedAction.EnergyMix:
                songs = MoodSongs(MoodChips.ById("energy"));
                break;
            case FeaturedAction.PersonalStation:
                songs = _mix?.Songs ?? await BuildStationAsync();
                break;
            case FeaturedAction.ArtistStation:
                songs = await ArtistStationAsync("Pritam");
                break;
            default:
                songs = [];
                break;
        }

        songs = library.Offerable(songs);
        if (songs.Length == 0)
        {
            songs = library.Offerable(recent.Concat(library.Liked).Concat(TopPlayed(20)).Concat(picks).Concat(trending));
        }

        return [.. songs.DistinctBy(s => s.Id).Take(50)];
    }

    private static Song[] TopPlayed(int max) =>
        [.. App.Library.SongStats.Values
            .OrderByDescending(s => s.Plays).ThenByDescending(s => s.Seconds)
            .Select(s => s.Song)
            .DistinctBy(s => s.Id)
            .Take(max)];

    private static async Task<Song[]> RadioFromAsync(Song? seed)
    {
        if (seed is null)
        {
            return [];
        }

        try
        {
            return (await EngineHost.Music.RadioAsync(seed.Id)).Songs;
        }
        catch (MusicException)
        {
            return [];
        }
    }

    private static async Task<Song[]> BuildStationAsync()
    {
        var library = App.Library;
        var mix = await BuildMixAsync(Taste.From(library), library.Recent);
        return mix?.Songs ?? [];
    }

    private static async Task<Song[]> ArtistStationAsync(string name)
    {
        var library = App.Library;
        var seed = library.SongStats.Values
            .Where(s => s.Song.ArtistLine.Contains(name, StringComparison.OrdinalIgnoreCase)
                || s.Song.Artists.Any(a => a.Name.Contains(name, StringComparison.OrdinalIgnoreCase)))
            .OrderByDescending(s => s.Plays)
            .Select(s => s.Song)
            .FirstOrDefault()
            ?? TopPlayed(1).FirstOrDefault()
            ?? library.Recent.FirstOrDefault()
            ?? library.Liked.FirstOrDefault();
        return await RadioFromAsync(seed);
    }

    private static Song[] MoodSongs(MoodChip mood)
    {
        var library = App.Library;
        var top = TopPlayed(60);
        if (mood.Keywords.Length == 0)
        {
            return library.Offerable(top);
        }

        var pool = library.Recent.Concat(library.Liked).Concat(top).DistinctBy(s => s.Id).ToArray();
        bool Matches(Song song)
        {
            var text = $"{song.Title} {song.ArtistLine} {song.Album?.Title}".ToLowerInvariant();
            return mood.Keywords.Any(k => text.Contains(k, StringComparison.Ordinal));
        }

        var matched = pool.Where(Matches).OrderBy(_ => Random.Shared.Next()).Take(16);
        var fill = mood.Id switch
        {
            "relax" => library.Recent,
            "feeling-blue" or "heartbreak" => library.Liked.Concat(library.Recent),
            "focus" => library.Liked.Concat(top),
            _ => top.Concat(library.Liked),
        };
        var songs = matched.Concat(fill).DistinctBy(s => s.Id).Take(40).ToArray();
        return library.Offerable(songs);
    }

    // MARK: snapshot

    private static Saved? ReadSnapshot()
    {
        try
        {
            var saved = File.Exists(SnapshotPath)
                ? JsonSerializer.Deserialize<Saved>(File.ReadAllText(SnapshotPath), SnapshotJson)
                : null;
            // A snapshot from an older Home lacks these; it is ignored rather than half-drawn.
            return saved is { Picks: not null, Charts: not null, Trending: not null, YouTube: not null, ArtistPhotos: not null }
                ? saved
                : null;
        }
        catch (Exception)
        {
            return null; // an old or damaged snapshot only costs the fast start
        }
    }

    private static void WriteSnapshot(Saved state)
    {
        try
        {
            File.WriteAllText(SnapshotPath, JsonSerializer.Serialize(state, SnapshotJson));
        }
        catch (Exception)
        {
            // Next launch loads from the network instead.
        }
    }
}
