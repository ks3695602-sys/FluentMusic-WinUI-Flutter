using System;
using FluentMusic.Core;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.Foundation;
using Windows.UI;

namespace FluentMusic.Helpers;

/// <summary>The first card of the Home board: Play Again / Start Here, in warm red.</summary>
public sealed record HomeMixCard(
    string Eyebrow,
    string Title,
    string Subtitle,
    Artwork? Cover0,
    Artwork? Cover1,
    Artwork? Cover2,
    Brush Background)
{
    public Visibility Cover1Visibility => Cover1 is null ? Visibility.Collapsed : Visibility.Visible;

    public Visibility Cover2Visibility => Cover2 is null ? Visibility.Collapsed : Visibility.Visible;
}

/// <summary>A Top Pick tile: the song, a short editorial eyebrow and its own gradient.</summary>
public sealed record HomePickCard(Song Song, string Eyebrow, Brush Background)
{
    public Artwork? Artwork => Song.Artwork;

    public string Title => Song.Title;

    public string Artist => Song.ArtistLine;
}

/// <summary>Picks the home template for each card on the board.</summary>
public sealed partial class HomeCardTemplateSelector : DataTemplateSelector
{
    public DataTemplate? Mix { get; set; }

    public DataTemplate? Pick { get; set; }

    protected override DataTemplate SelectTemplateCore(object item) =>
        (item is HomeMixCard ? Mix : Pick)!;

    protected override DataTemplate SelectTemplateCore(object item, DependencyObject container) =>
        SelectTemplateCore(item);
}

/// <summary>
/// The Home board's palette: vivid Apple Music Bento gradients. Red leads for the mix,
/// picks cycle blue, green, orange, yellow, red, with no purple.
/// </summary>
public static class HomeCards
{
    private static readonly string[] Eyebrows =
    [
        "For you", "Fresh find", "Up next", "On repeat",
        "Just for you", "Try this", "New find", "Discover",
        "A gem", "Radio", "Picked", "More like it",
    ];

    // Blue, green, orange, yellow, red. Each row is top-left, middle, bottom-right.
    private static readonly uint[][] Picks =
    [
        [0x3E9BFF, 0x1D6BFF, 0x0B3FC2],
        [0x3DDC97, 0x14B87A, 0x087A55],
        [0xFFB347, 0xFF7A1A, 0xD94E0A],
        [0xFFD84D, 0xF5B400, 0xC98A00],
        [0xFF6B81, 0xF43F5E, 0xB91C3C],
    ];

    public static Brush MixBackground() => Gradient(0xFF7A59, 0xFF3F5F, 0xC81E46);

    public static Brush PickBackground(int index)
    {
        var colors = Picks[index % Picks.Length];
        return Gradient(colors[0], colors[1], colors[2]);
    }

    public static string PickEyebrow(int index) => Eyebrows[index % Eyebrows.Length];

    private static Brush Gradient(uint start, uint middle, uint end) => new LinearGradientBrush
    {
        StartPoint = new Point(0, 0),
        EndPoint = new Point(1, 1),
        GradientStops =
        {
            new GradientStop { Color = Opaque(start), Offset = 0 },
            new GradientStop { Color = Opaque(middle), Offset = 0.55 },
            new GradientStop { Color = Opaque(end), Offset = 1 },
        },
    };

    private static Color Opaque(uint rgb) =>
        Color.FromArgb(255, (byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);
}
