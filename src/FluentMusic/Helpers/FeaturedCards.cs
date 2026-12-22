using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using FluentMusic.Core;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Imaging;

namespace FluentMusic.Helpers;

/// <summary>What a featured card does when it is played or opened.</summary>
public enum FeaturedAction
{
    Recap,
    NewMusic,
    HeavyRotation,
    Discovery,
    EnergyMix,
    PersonalStation,
    ArtistStation,
}

/// <summary>An editorial card at the top of Home: art with its title baked in, and a mix behind it.
/// The artist-station poster also carries three round artist photos over its blank circles.</summary>
public sealed class FeaturedCard : INotifyPropertyChanged
{
    private Artwork? _photo0;
    private Artwork? _photo1;
    private Artwork? _photo2;

    public FeaturedCard(string id, string title, string subtitle, string image, FeaturedAction action)
    {
        Id = id;
        Title = title;
        Subtitle = subtitle;
        Action = action;
        Image = new BitmapImage(new Uri($"ms-appx:///Assets/Cards/{image}")) { DecodePixelWidth = 720 };
    }

    public event PropertyChangedEventHandler? PropertyChanged;

    public string Id { get; }

    public string Title { get; }

    public string Subtitle { get; }

    public FeaturedAction Action { get; }

    public BitmapImage Image { get; }

    public Artwork? Photo0 => _photo0;

    public Artwork? Photo1 => _photo1;

    public Artwork? Photo2 => _photo2;

    public Visibility PhotoLayerVisibility =>
        Action == FeaturedAction.ArtistStation ? Visibility.Visible : Visibility.Collapsed;

    public Visibility Photo0Visibility => _photo0 is null ? Visibility.Collapsed : Visibility.Visible;

    public Visibility Photo1Visibility => _photo1 is null ? Visibility.Collapsed : Visibility.Visible;

    public Visibility Photo2Visibility => _photo2 is null ? Visibility.Collapsed : Visibility.Visible;

    /// <summary>Sets the three artist photos (largest circle first); unchanged photos are ignored.</summary>
    public void SetPhotos(Artwork? photo0, Artwork? photo1, Artwork? photo2)
    {
        if (Equals(_photo0, photo0) && Equals(_photo1, photo1) && Equals(_photo2, photo2))
        {
            return;
        }

        _photo0 = photo0;
        _photo1 = photo1;
        _photo2 = photo2;
        foreach (var name in new[]
        {
            nameof(Photo0), nameof(Photo0Visibility),
            nameof(Photo1), nameof(Photo1Visibility),
            nameof(Photo2), nameof(Photo2Visibility),
        })
        {
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
        }
    }
}

/// <summary>A mood chip: a square tile and the name under it.</summary>
public sealed class MoodChip
{
    public MoodChip(string id, string name, string image, params string[] keywords)
    {
        Id = id;
        Name = name;
        Keywords = keywords;
        Image = new BitmapImage(new Uri($"ms-appx:///Assets/Cards/{image}")) { DecodePixelWidth = 512 };
    }

    public string Id { get; }

    public string Name { get; }

    public string[] Keywords { get; }

    public BitmapImage Image { get; }
}

/// <summary>The featured row and the mood chips, in the order Home draws them.</summary>
public static class FeaturedCards
{
    public static readonly FeaturedCard[] All =
    [
        new("replay-26", "Replay '26", "Hit rewind on your albums", "TopPicks/replay-26.jpg", FeaturedAction.Recap),
        new("new-music", "New Music", "Fresh picks made for you", "TopPicks/new-music.jpg", FeaturedAction.NewMusic),
        new("heavy-rotation", "Heavy Rotation", "The songs you keep coming back to", "TopPicks/heavy-rotation.jpg", FeaturedAction.HeavyRotation),
        new("discovery-station", "Discovery Station", "New sounds from what you play", "TopPicks/discovery-station.jpg", FeaturedAction.Discovery),
        new("your-station", "Your Station", "Made for You", "TopPicks/your-station.jpg", FeaturedAction.PersonalStation),
        new("energy-mix", "Energy", "Mood for You: high-voltage tracks", "TopPicks/energy-mix.jpg", FeaturedAction.EnergyMix),
        new("pritam-station", "Pritam & Similar Artists", "Featuring Pritam", "TopPicks/pritam-station.jpg", FeaturedAction.ArtistStation),
    ];

    public static FeaturedCard? ById(string id) => Array.Find(All, c => c.Id == id);

    /// <summary>The Top Picks row: editorial cards alternating with the songs picked for the listener,
    /// any songs beyond the last card following on at the end.</summary>
    public static FeaturedTile[] Mix(IEnumerable<Song> picks, int maxSongs = 14)
    {
        var songs = picks.Take(maxSongs).ToArray();
        var items = new List<FeaturedTile>(All.Length + songs.Length);
        for (var i = 0; i < All.Length || i < songs.Length; i++)
        {
            if (i < All.Length) items.Add(FeaturedTile.Of(All[i]));
            if (i < songs.Length) items.Add(FeaturedTile.Of(songs[i]));
        }

        return [.. items];
    }
}

/// <summary>One tile of the Top Picks row: either an editorial card or a picked song.</summary>
public sealed class FeaturedTile
{
    private FeaturedTile(FeaturedCard? card, Song? song)
    {
        Card = card;
        Song = song;
    }

    public FeaturedCard? Card { get; }

    public Song? Song { get; }

    public Visibility CardVisibility => Card is null ? Visibility.Collapsed : Visibility.Visible;

    public Visibility SongVisibility => Song is null ? Visibility.Collapsed : Visibility.Visible;

    public string Tooltip => Card?.Title ?? Song?.Title ?? "";

    public static FeaturedTile Of(FeaturedCard card) => new(card, null);

    public static FeaturedTile Of(Song song) => new(null, song);
}

public static class MoodChips
{
    public static readonly MoodChip[] All =
    [
        new("energy", "Energy", "Moods/energy.png",
            "party", "dance", "beat", "drop", "fire", "energy", "rave", "club", "naach", "dhamaka", "power", "rock", "edm", "remix", "bass", "hype", "workout", "gym"),
        new("relax", "Relax", "Moods/relax.png",
            "relax", "calm", "chill", "lofi", "lo-fi", "sleep", "peace", "soft", "slow", "acoustic", "ambient", "dream", "breeze", "ocean", "rain", "night", "sukoon", "aaram"),
        new("feeling-blue", "Feeling Blue", "Moods/feeling-blue.png",
            "sad", "blue", "cry", "tears", "lonely", "alone", "broken", "miss", "yaad", "judai", "dard", "tanha", "regret", "sorry", "hurt", "pain", "lost", "rain"),
        new("feel-good", "Feel Good", "Moods/feel-good.png",
            "happy", "good", "smile", "sun", "shine", "love", "pyaar", "khushi", "mast", "fun", "joy", "summer", "holiday", "golden", "feel"),
        new("focus", "Focus", "Moods/focus.png",
            "focus", "study", "lofi", "lo-fi", "instrumental", "piano", "ambient", "chill", "calm", "soft", "sleep", "dream", "meditation", "peace", "acoustic", "theme", "ost", "soundtrack"),
        new("heartbreak", "Heartbreak", "Moods/heartbreak.png",
            "heart", "break", "love", "pyaar", "ishq", "dil", "bewafa", "judai", "yaad", "sad", "tears", "miss", "alone", "pain", "dard", "broken", "goodbye", "without"),
        new("on-repeat", "On Repeat", "Moods/on-repeat.png"),
    ];

    public static MoodChip ById(string id) =>
        Array.Find(All, m => m.Id == id) ?? All[0];
}
