using System.IO;

namespace FluentMusic.Helpers;

/// <summary>
/// One selectable FluentMusic icon: the name Settings shows and the bundled PNG (title bar,
/// notifications) and multi-size ICO (window, taskbar, tray, mini player) that carry it.
/// </summary>
public sealed class AppIconStyle
{
    public required string Id { get; init; }
    public required string Name { get; init; }
    public required string PngPath { get; init; }
    public required string IcoPath { get; init; }
    public required string PngUri { get; init; }
}

/// <summary>
/// The app icon catalogue. The artwork lives in Assets/Icons, one cropped, watermark-free
/// 256 px PNG and matching ICO per style; Classic reuses the original bundled icon.
/// Settings stores the style ids and every surface resolves them through here, so an
/// unknown or hand-edited id falls back to Default (Liquid Glass) instead of failing.
/// </summary>
public static class AppIcons
{
    public const string DefaultId = "default-liquid";

    private static readonly AppIconStyle[] Catalogue = Build();
    private static readonly Dictionary<string, AppIconStyle> ById =
        Catalogue.ToDictionary(style => style.Id, StringComparer.OrdinalIgnoreCase);

    /// <summary>Every style, in the order the Settings pickers list them.</summary>
    public static IReadOnlyList<AppIconStyle> Styles => Catalogue;

    /// <summary>The style with this id, or Default (Liquid Glass) when it is unknown or empty.</summary>
    public static AppIconStyle Resolve(string? id)
    {
        if (!string.IsNullOrWhiteSpace(id) && ById.TryGetValue(id.Trim(), out var style))
        {
            return style;
        }

        return ById[DefaultId];
    }

    private static AppIconStyle[] Build()
    {
        var assets = Path.Combine(AppContext.BaseDirectory, "Assets");
        var icons = Path.Combine(assets, "Icons");

        AppIconStyle Bundled(string id, string name) => new()
        {
            Id = id,
            Name = name,
            PngPath = Path.Combine(icons, id + ".png"),
            IcoPath = Path.Combine(icons, id + ".ico"),
            PngUri = $"ms-appx:///Assets/Icons/{id}.png",
        };

        return
        [
            Bundled("default-flat", "Default (Flat)"),
            Bundled("default-liquid", "Default (Liquid Glass)"),
            Bundled("default-dark", "Default Dark"),
            Bundled("dark-graphite", "Default Dark (Flat)"),
            Bundled("liquid-glass-dark", "Liquid Glass Dark"),
            Bundled("liquid-glass-orb", "Liquid Glass Orb"),
            Bundled("dark-round", "Dark Round"),
            Bundled("clear-glass", "Clear Glass"),
            Bundled("monochrome", "Monochrome"),
            Bundled("tinted-purple", "Tinted Purple"),
            Bundled("tinted-amber", "Tinted Amber"),
            Bundled("tinted-green", "Tinted Green"),
            Bundled("tinted-blue", "Tinted Blue"),
            Bundled("neon-purple", "Neon Purple"),
            Bundled("neon-red", "Neon Red"),
            Bundled("neon-green", "Neon Green"),
            Bundled("neon-amber", "Neon Amber"),
            Bundled("neon-cyan", "Neon Cyan"),
            new AppIconStyle
            {
                Id = "classic",
                Name = "FluentMusic Classic",
                PngPath = Path.Combine(assets, "icon.png"),
                IcoPath = Path.Combine(assets, "icon.ico"),
                PngUri = "ms-appx:///Assets/icon.png",
            },
        ];
    }
}
