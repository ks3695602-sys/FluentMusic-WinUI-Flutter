using System.Text.Json;
using System.Text.Json.Serialization;

namespace FluentMusic.Core;

/// <summary>How the app looks: the system's, or the listener's.</summary>
public enum Theme
{
    System,
    Light,
    Dark,
}

/// <summary>The window backdrop material: Mica, Mica Alt, Desktop Acrylic, or Mica with an Acrylic sidebar.</summary>
public enum WindowMaterial
{
    Mica,
    MicaAlt,
    Acrylic,
    MicaAcrylic,
}

/// <summary>How much of the songs kept from listening may take; downloads don't count.</summary>
public enum CacheLimit : long
{
    Small = 500_000_000,
    Standard = 1_000_000_000,
    Large = 2_000_000_000,
    Huge = 5_000_000_000,
}

/// <summary>How the saved collections are ordered.</summary>
public enum LibrarySort
{
    Recent,
    Title,
    Artist,
}

/// <summary>How Liked Songs is ordered.</summary>
public enum SongSort
{
    Recent,
    Title,
    Artist,
    MostPlayed,
}

/// <summary>
/// The capsule's liquid glass, tuned live in Glass Lab. One set is kept for each theme;
/// the values go straight to the HLSL glass brush, whose setters reject out-of-range
/// values, so <see cref="Normalize"/> keeps each one inside the range it accepts.
/// </summary>
public sealed class GlassSettings
{
    /// <summary>The tuned dark-theme glass: the default look. These are the values a fresh
    /// <see cref="GlassSettings"/> begins with; the light theme overrides them in <see cref="Light"/>.</summary>
    public static GlassSettings Dark() => new();

    /// <summary>The tuned light-theme glass.</summary>
    public static GlassSettings Light() => new()
    {
        CornerRadius = 29,
        BlurRadius = 3,
        RefractionStrength = 42,
        DispersionStrength = 2.9,
        GlassThickness = 70,
        BezelWidth = 18,
        RefractiveIndex = 1.51,
        HighlightStrength = 0.9,
        HighlightSharpness = 3.7,
        SpecularWidth = 1.15,
        InnerShadowStrength = 0.18,
        TintRed = 1,
        TintGreen = 1,
        TintBlue = 1,
        TintOpacity = 0.59,
        Saturation = 1.2,
        RefFresnelRange = 16,
        RefFresnelFactor = 40,
        RefFresnelHardness = 30,
    };

    /// <summary>How round the capsule's corners are, in DIPs; 29 is a full stadium on a 58px bar.</summary>
    public double CornerRadius { get; set; } = 26;

    /// <summary>How much the content behind the glass is blurred, in DIPs.</summary>
    public double BlurRadius { get; set; } = 3.5;

    /// <summary>How strongly the bezel bends the page behind it.</summary>
    public double RefractionStrength { get; set; } = 98;

    /// <summary>How deep the glass edge is, in DIPs; thicker glass bends more of what is behind.</summary>
    public double GlassThickness { get; set; } = 55;

    /// <summary>How wide the curved rim around the glass is, in DIPs.</summary>
    public double BezelWidth { get; set; } = 14;

    /// <summary>The glass's refractive index; 1.42 is near common glass.</summary>
    public double RefractiveIndex { get; set; } = 2.5;

    /// <summary>How much colours split along the rim, like a prism.</summary>
    public double DispersionStrength { get; set; } = 3.4;

    /// <summary>How bright the specular highlight along the rim is.</summary>
    public double HighlightStrength { get; set; } = 1;

    /// <summary>How tight the highlight edge stays.</summary>
    public double HighlightSharpness { get; set; } = 2.7;

    /// <summary>How far the specular rim reaches into the glass, in DIPs.</summary>
    public double SpecularWidth { get; set; } = 2.65;

    /// <summary>How dark the edge just inside the rim is.</summary>
    public double InnerShadowStrength { get; set; } = 0.29;

    /// <summary>The tint colour's red channel, 0 to 1.</summary>
    public double TintRed { get; set; } = 0.07;

    /// <summary>The tint colour's green channel, 0 to 1.</summary>
    public double TintGreen { get; set; } = 0.075;

    /// <summary>The tint colour's blue channel, 0 to 1.</summary>
    public double TintBlue { get; set; } = 0.095;

    /// <summary>How opaque the tint is; lower lets more of the page through.</summary>
    public double TintOpacity { get; set; } = 0.39;

    /// <summary>Boosts the colours of what shows through the glass.</summary>
    public double Saturation { get; set; } = 1.25;

    /// <summary>How far the Fresnel edge glow reaches from the rim.</summary>
    public double RefFresnelRange { get; set; } = 19;

    /// <summary>How strong the Fresnel edge glow is.</summary>
    public double RefFresnelFactor { get; set; } = 25;

    /// <summary>How sharply the Fresnel edge glow falls off.</summary>
    public double RefFresnelHardness { get; set; } = 6;

    /// <summary>Keeps every value inside the range the HLSL glass brush accepts.</summary>
    public void Normalize()
    {
        CornerRadius = Clamp(CornerRadius, 0, 58, 26);
        BlurRadius = Clamp(BlurRadius, 0, 64, 3.5);
        RefractionStrength = Clamp(RefractionStrength, 0, 128, 98);
        GlassThickness = Clamp(GlassThickness, 0, 256, 55);
        BezelWidth = Clamp(BezelWidth, 1, 256, 14);
        RefractiveIndex = Clamp(RefractiveIndex, 1, 3.5, 2.5);
        DispersionStrength = Clamp(DispersionStrength, 0, 16, 3.4);
        HighlightStrength = Clamp(HighlightStrength, 0, 4, 1);
        HighlightSharpness = Clamp(HighlightSharpness, 0.25, 64, 2.7);
        SpecularWidth = Clamp(SpecularWidth, 0.25, 32, 2.65);
        InnerShadowStrength = Clamp(InnerShadowStrength, 0, 1, 0.29);
        TintRed = Clamp(TintRed, 0, 1, 0.07);
        TintGreen = Clamp(TintGreen, 0, 1, 0.075);
        TintBlue = Clamp(TintBlue, 0, 1, 0.095);
        TintOpacity = Clamp(TintOpacity, 0, 1, 0.39);
        Saturation = Clamp(Saturation, 0, 4, 1.25);
        RefFresnelRange = Clamp(RefFresnelRange, 0, 100, 19);
        RefFresnelFactor = Clamp(RefFresnelFactor, 0, 100, 25);
        RefFresnelHardness = Clamp(RefFresnelHardness, 0, 100, 6);
    }

    private static double Clamp(double value, double min, double max, double fallback)
        => double.IsFinite(value) ? Math.Clamp(value, min, max) : fallback;
}

/// <summary>
/// What the listener has chosen, each saved the moment it changes.
///
/// The same choices the Mac app makes, with the same names and the same defaults:
/// the theme, the drifting player colours, the lyrics services and how they behave,
/// what is remembered, and how much is kept on disk. The Windows-only ones (closing to
/// the tray, FluentMusic's own volume) live here too.
///
/// The settings belong to the engine, not to the shell: the engine reads them - the
/// lyrics services, the cache limit, the history - and the shell writes them.
/// </summary>
public sealed class Settings
{
    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        WriteIndented = true,
        Converters =
        {
            new JsonStringEnumConverter<Theme>(),
            new JsonStringEnumConverter<WindowMaterial>(),
            new JsonStringEnumConverter<CacheLimit>(),
            new JsonStringEnumConverter<LyricsSource>(),
            new JsonStringEnumConverter<LibrarySort>(),
            new JsonStringEnumConverter<SongSort>(),
        },
    };

    private static Settings? _current;

    /// <summary>The settings of this install.</summary>
    public static Settings Current => _current ??= Load();

    /// <summary>Where the settings live.</summary>
    public static string Path => System.IO.Path.Combine(DataPaths.Root, "settings.json");

    /// <summary>How the app looks.</summary>
    public Theme Theme { get; set; } = Theme.System;

    /// <summary>The backdrop the window is drawn over: Mica, Mica Alt, Desktop Acrylic,
    /// or Mica with an Acrylic sidebar.</summary>
    public WindowMaterial WindowMaterial { get; set; } = WindowMaterial.MicaAcrylic;

    /// <summary>The icon style on the main window, taskbar button and notifications.</summary>
    public string AppIconWindow { get; set; } = "default-liquid";

    /// <summary>The icon style in the notification area (system tray).</summary>
    public string AppIconTray { get; set; } = "default-liquid";

    /// <summary>The icon style of the small logo beside the app name in the title bar.</summary>
    public string AppIconTitleBar { get; set; } = "default-liquid";

    /// <summary>The icon style on the compact mini player window.</summary>
    public string AppIconMiniPlayer { get; set; } = "default-liquid";

    /// <summary>The capsule's liquid glass in the dark theme.</summary>
    public GlassSettings GlassDark { get; set; } = GlassSettings.Dark();

    /// <summary>The capsule's liquid glass in the light theme.</summary>
    public GlassSettings GlassLight { get; set; } = GlassSettings.Light();

    /// <summary>The cover's colours drift behind Now Playing; off, they hold still.</summary>
    public bool AnimatesPlayerBackground { get; set; } = true;

    /// <summary>Every lyrics service, best first; the order decides which answer wins.</summary>
    public List<LyricsSource> LyricsSourceOrder { get; set; } =
        [LyricsSource.LrcRed, LyricsSource.YouLyPlus, LyricsSource.BetterLyrics, LyricsSource.Lrclib];

    /// <summary>The services the listener turned off.</summary>
    public List<LyricsSource> DisabledLyricsSources { get; set; } = [];

    /// <summary>Words rise as they start and held notes swell.</summary>
    public bool LyricsMotion { get; set; } = true;

    /// <summary>The size of a sung line, in effective pixels; backing vocals follow at 70%.
    /// Kept between 14 and 32, the slider's ends.</summary>
    public double LyricsFontSize
    {
        get => Math.Clamp(_lyricsFontSize, 14, 32);
        set => _lyricsFontSize = Math.Clamp(value, 14, 32);
    }

    private double _lyricsFontSize = 28;

    /// <summary>The old three-step size, read once from an earlier settings file and never
    /// written: Small and Large keep their place either side of the default.</summary>
    [JsonPropertyName("lyricsSize")]
    public string? LegacyLyricsSize
    {
        get => null;
        set => _lyricsFontSize = value switch
        {
            "Small" => 16,
            "Large" => 24,
            _ => _lyricsFontSize,
        };
    }

    /// <summary>Backing vocals are shown smaller, under their line.</summary>
    public bool ShowsBackingVocals { get; set; } = true;

    /// <summary>The second singer of a duet on the right; off, every line sits on the left.</summary>
    public bool DuetSides { get; set; } = true;

    /// <summary>Off, nothing played is added to history, Quick picks or stats.</summary>
    public bool SavesListeningHistory { get; set; } = true;

    /// <summary>Off, what is searched for is not remembered.</summary>
    public bool SavesSearchHistory { get; set; } = true;

    /// <summary>Off, the library stays on this PC: likes and saves aren't read from or sent to the account.</summary>
    public bool SyncsYouTubeLibrary { get; set; } = true;

    /// <summary>Off, plays aren't filed in the account's YouTube history.</summary>
    public bool SendsPlaysToYouTube { get; set; } = true;

    /// <summary>How much of the songs kept from listening may take.</summary>
    public CacheLimit CacheLimit { get; set; } = CacheLimit.Standard;

    /// <summary>When the queue ends, the radio of the last song keeps it going.</summary>
    public bool Autoplay { get; set; } = true;

    /// <summary>The tallest picture a video starts at, in lines (720, 1080…); 0 lets it follow
    /// the connection. 1080p unless chosen otherwise. A video offering less plays its best below it.</summary>
    public int VideoQuality
    {
        get => _videoQuality;
        set => _videoQuality = VideoQualities.Contains(value) ? value : 1080;
    }

    public static readonly int[] VideoQualities = [0, 2160, 1440, 1080, 720, 480, 360, 240, 144];

    private int _videoQuality = 1080;

    /// <summary>Videos in the sidebar, on by default with the tuned Liquid Glass setup;
    /// the listener can turn them off in Settings.</summary>
    public bool ShowsVideos { get; set; } = true;

    /// <summary>At a video's end, the next in Up Next starts after a short countdown.</summary>
    public bool AutoplaysVideos { get; set; } = true;

    /// <summary>The watch page's theater layout: the video across the whole page on black, the
    /// details and Up Next under it; off, Up Next sits beside the video.</summary>
    public bool VideoTheater { get; set; }

    /// <summary>Buttons beside previous and next jump back or ahead within the song.</summary>
    public bool ShowsSkipButtons { get; set; } = true;

    /// <summary>How far those buttons jump. Only the four the settings offer are kept;
    /// anything else reads as ten seconds, the Mac's default.</summary>
    public int SkipSeconds
    {
        get => _skipSeconds;
        set => _skipSeconds = SkipIntervals.Contains(value) ? value : 10;
    }

    public static readonly int[] SkipIntervals = [5, 10, 15, 30];

    private int _skipSeconds = 10;

    /// <summary>Closing the window keeps FluentMusic in the notification area, still playing.</summary>
    public bool CloseToTray { get; set; } = true;

    /// <summary>FluentMusic's own volume, under the system's.</summary>
    public double Volume { get; set; } = 100;

    /// <summary>Loud masters are brought down to YouTube's -14 LUFS target, so songs play at
    /// a similar volume. Quiet ones are left alone rather than boosted.</summary>
    public bool NormalizesVolume { get; set; } = true;

    /// <summary>Songs overlap as one ends and the next begins, the old fading out as the new
    /// fades in. Skips get a short fade too, so changing songs never cuts off mid-note.</summary>
    public bool Crossfades { get; set; } = true;

    /// <summary>How long songs overlap, in seconds; kept between 1 and 12, as on the Mac.</summary>
    public double CrossfadeSeconds
    {
        get => _crossfadeSeconds;
        set => _crossfadeSeconds = double.IsFinite(value) ? Math.Clamp(Math.Round(value), 1, 12) : 5;
    }

    private double _crossfadeSeconds = 5;

    /// <summary>The playing song on the listener's Discord profile, through the Discord app on this PC.</summary>
    public bool SharesOnDiscord { get; set; }

    /// <summary>A notification with the song while FluentMusic is in the background.</summary>
    public bool ShowsSongNotifications { get; set; } = true;

    /// <summary>FluentMusic asks GitHub for a newer Windows build every couple of minutes
    /// while it runs, so an update is waiting when the listener wants it.</summary>
    public bool ChecksForUpdates { get; set; } = true;

    /// <summary>How saved albums, playlists and artists are ordered in the library.</summary>
    public LibrarySort LibrarySort { get; set; } = LibrarySort.Recent;

    /// <summary>How Liked Songs is ordered.</summary>
    public SongSort SongSort { get; set; } = SongSort.Recent;

    /// <summary>FluentMusic starts with Windows, so the music is a click away after sign-in.</summary>
    public bool OpenAtLogin { get; set; }

    /// <summary>The last window position and size, in physical pixels: where the listener
    /// left FluentMusic. Zero width or height means no placement has been saved yet.</summary>
    public int WindowLeft { get; set; }

    public int WindowTop { get; set; }

    public int WindowWidth { get; set; }

    public int WindowHeight { get; set; }

    /// <summary>The window was maximised when it was last closed.</summary>
    public bool WindowMaximized { get; set; }

    /// <summary>How much the window's content is scaled, as a browser's zoom: 1 is 100%.</summary>
    public double UiZoom { get; set; } = 1;

    /// <summary>Show global charts and trending songs on Home, even when they don't match your taste.</summary>
    public bool ShowsGlobalContent { get; set; } = true;

    /// <summary>The audio render device FluentMusic plays through; null is the system default.</summary>
    public string? AudioDeviceId { get; set; }

    /// <summary>Download lossless FLAC from the listener's lossless server instead of YouTube streams.
    /// Only takes effect once <see cref="LosslessServerUrl"/> is set.</summary>
    public bool LosslessDownloads { get; set; }

    /// <summary>The lossless server's address, typed in by the listener; null until they do.</summary>
    public string? LosslessServerUrl { get; set; }

    /// <summary>The lossless server's signing secret, if it asks for one; null signs nothing.</summary>
    public string? LosslessServerSecret { get; set; }

    /// <summary>True when lossless downloads are on and there is a server to take them from.</summary>
    [JsonIgnore]
    public bool UsesLosslessServer => LosslessDownloads && !string.IsNullOrWhiteSpace(LosslessServerUrl);

    /// <summary>Raised when a setting changes, so what listens to it can follow.</summary>
    public event Action<Settings>? Changed;

    /// <summary>The services to ask, best first.</summary>
    [JsonIgnore]
    public IReadOnlyList<LyricsSource> LyricsSources =>
        LyricsSourceOrder.Where(s => !DisabledLyricsSources.Contains(s)).ToList();

    /// <summary>Whether a service is on.</summary>
    public bool IsEnabled(LyricsSource source) => !DisabledLyricsSources.Contains(source);

    /// <summary>Turns a service on or off. The last one cannot be turned off: the lyrics
    /// need somewhere to come from.</summary>
    public void SetEnabled(LyricsSource source, bool on)
    {
        if (on)
        {
            DisabledLyricsSources.Remove(source);
            return;
        }

        if (LyricsSources.Count > 1)
        {
            DisabledLyricsSources.Add(source);
        }
    }

    /// <summary>Changes a setting and writes the file.</summary>
    public void Update(Action<Settings> change)
    {
        change(this);
        Save();
        Changed?.Invoke(this);
    }

    /// <summary>Writes the settings to their file.</summary>
    public void Save()
    {
        try
        {
            var directory = System.IO.Path.GetDirectoryName(Path);
            if (!string.IsNullOrEmpty(directory))
            {
                Directory.CreateDirectory(directory);
            }

            File.WriteAllText(Path, JsonSerializer.Serialize(this, Options));
        }
        catch (Exception)
        {
            // Settings that cannot be written are settings that keep their defaults.
        }
    }

    /// <summary>Reads the settings, falling back to the defaults. The path is a parameter so
    /// a file can be read from somewhere else (the old shell-settings.json, or a test).</summary>
    public static Settings Load(string? path = null)
    {
        try
        {
            // The old name is only a fallback for the default path, not for a file asked for.
            var fallback = path is null;
            path ??= Path;
            if (!File.Exists(path) && fallback)
            {
                path = System.IO.Path.Combine(DataPaths.Root, "shell-settings.json");
            }

            if (!File.Exists(path))
            {
                return new Settings();
            }

            var settings = JsonSerializer.Deserialize<Settings>(File.ReadAllText(path), Options);
            if (settings is null)
            {
                return new Settings();
            }

            // Services added in a later version join at the end of a saved order.
            var known = settings.LyricsSourceOrder
                .Concat([LyricsSource.LrcRed, LyricsSource.YouLyPlus, LyricsSource.BetterLyrics, LyricsSource.Lrclib])
                .Distinct()
                .ToList();
            // lrc.red is the new word-synced source: give it the top slot for existing
            // profiles too, unless the listener already ordered it themselves.
            if (known.Remove(LyricsSource.LrcRed))
            {
                known.Insert(0, LyricsSource.LrcRed);
            }
            settings.LyricsSourceOrder = known;

            // A file written before Glass Lab existed gets the tuned glass; a hand-edited
            // file gets anything out of range brought back inside it.
            settings.GlassDark ??= GlassSettings.Dark();
            settings.GlassLight ??= GlassSettings.Light();
            settings.GlassDark.Normalize();
            settings.GlassLight.Normalize();

            // The Liquid Glass tile is the default now. A profile saved while the older
            // dark tile was the default moves over once, in all four icon slots; the
            // file is rewritten so the migration does not run again.
            var migratedIcon = false;
            migratedIcon |= MoveLegacyIcon(settings.AppIconWindow, id => settings.AppIconWindow = id);
            migratedIcon |= MoveLegacyIcon(settings.AppIconTray, id => settings.AppIconTray = id);
            migratedIcon |= MoveLegacyIcon(settings.AppIconTitleBar, id => settings.AppIconTitleBar = id);
            migratedIcon |= MoveLegacyIcon(settings.AppIconMiniPlayer, id => settings.AppIconMiniPlayer = id);
            if (migratedIcon && fallback)
            {
                settings.Save();
            }

            return settings;
        }
        catch (Exception)
        {
            return new Settings();
        }
    }

    /// <summary>Moves the old default icon id to the Liquid Glass tile, keeping any other choice.</summary>
    private static bool MoveLegacyIcon(string? id, Action<string> set)
    {
        if (!string.Equals(id, "default-dark", StringComparison.OrdinalIgnoreCase))
        {
            return false;
        }

        set("default-liquid");
        return true;
    }
}
