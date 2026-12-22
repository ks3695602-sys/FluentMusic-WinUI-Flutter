using FluentMusic.Core;

namespace FluentMusic.Core.Tests;

/// <summary>
/// The settings: what the listener chose, kept in one file, with defaults that hold
/// when the file is missing or damaged.
/// </summary>
public class SettingsTests
{
    [Fact]
    public void ADamagedFileLeavesTheDefaults()
    {
        var file = Path.Combine(Fixtures.Scratch, $"settings-broken-{Guid.NewGuid():N}.json");
        File.WriteAllText(file, "{ this is not json");

        var settings = Settings.Load(file);

        Assert.True(settings.CloseToTray);
        Assert.True(settings.Autoplay);
        Assert.Equal(100, settings.Volume);
        Assert.Equal(4, settings.LyricsSources.Count);
    }

    [Fact]
    public void AMissingFileLeavesTheDefaults()
    {
        var settings = Settings.Load(Path.Combine(Fixtures.Scratch, $"settings-gone-{Guid.NewGuid():N}.json"));

        Assert.True(settings.CloseToTray);
        Assert.Equal(100, settings.Volume);
        Assert.Equal(WindowMaterial.MicaAcrylic, settings.WindowMaterial);
        Assert.Equal("default-liquid", settings.AppIconWindow);
        Assert.Equal("default-liquid", settings.AppIconTray);
        Assert.Equal("default-liquid", settings.AppIconTitleBar);
        Assert.Equal("default-liquid", settings.AppIconMiniPlayer);
        Assert.True(settings.ShowsVideos);
        Assert.Equal(28, settings.LyricsFontSize);
    }

    [Fact]
    public void LosslessDownloadsHaveNoServerUntilOneIsTypedIn()
    {
        var settings = Settings.Load(Path.Combine(Fixtures.Scratch, $"settings-lossless-{Guid.NewGuid():N}.json"));

        Assert.Null(settings.LosslessServerUrl);
        Assert.Null(settings.LosslessServerSecret);

        // Turned on with nowhere to download from, it stays the ordinary download.
        settings.LosslessDownloads = true;
        Assert.False(settings.UsesLosslessServer);

        settings.LosslessServerUrl = "https://example.com/a/token/";
        Assert.True(settings.UsesLosslessServer);
    }

    [Theory]
    [InlineData("https://example.com/a/token/", true)]
    [InlineData("http://192.168.1.4:8080/a/token", true)]
    [InlineData("  https://example.com/  ", true)]
    [InlineData("example.com/a/token", false)]
    [InlineData("ftp://example.com/", false)]
    [InlineData("", false)]
    [InlineData(null, false)]
    public void ALosslessServerIsAnHttpAddress(string? url, bool valid) =>
        Assert.Equal(valid, LosslessServer.IsValidUrl(url));

    [Fact]
    public void TheChoicesSurviveASaveAndLoad()
    {
        var settings = new Settings
        {
            CloseToTray = false,
            Autoplay = false,
            Volume = 42,
            LyricsMotion = false,
            ShowsBackingVocals = false,
            DuetSides = false,
            SavesListeningHistory = false,
            SavesSearchHistory = false,
            Theme = Theme.Dark,
            WindowMaterial = WindowMaterial.Acrylic,
            LyricsFontSize = 26,
            NormalizesVolume = false,
            Crossfades = false,
            CrossfadeSeconds = 9,
            SharesOnDiscord = true,
            CacheLimit = CacheLimit.Large,
            DisabledLyricsSources = [LyricsSource.BetterLyrics],
        };

        var text = System.Text.Json.JsonSerializer.Serialize(settings);
        var back = System.Text.Json.JsonSerializer.Deserialize<Settings>(text);

        Assert.NotNull(back);
        Assert.False(back!.CloseToTray);
        Assert.False(back.Autoplay);
        Assert.Equal(42, back.Volume);
        Assert.False(back.LyricsMotion);
        Assert.False(back.ShowsBackingVocals);
        Assert.False(back.DuetSides);
        Assert.False(back.SavesListeningHistory);
        Assert.False(back.SavesSearchHistory);
        Assert.Equal(Theme.Dark, back.Theme);
        Assert.Equal(WindowMaterial.Acrylic, back.WindowMaterial);
        Assert.Contains("\"WindowMaterial\":2", text);
        Assert.Equal(26, back.LyricsFontSize);
        Assert.False(back.NormalizesVolume);
        Assert.False(back.Crossfades);
        Assert.Equal(9, back.CrossfadeSeconds);
        Assert.True(back.SharesOnDiscord);
        Assert.Equal(CacheLimit.Large, back.CacheLimit);
        Assert.False(back.IsEnabled(LyricsSource.BetterLyrics));
        Assert.True(back.IsEnabled(LyricsSource.YouLyPlus));
    }

    [Fact]
    public void TheLastServiceCannotBeTurnedOff()
    {
        var settings = new Settings();

        // The lyrics need somewhere to come from.
        settings.SetEnabled(LyricsSource.YouLyPlus, false);
        settings.SetEnabled(LyricsSource.BetterLyrics, false);
        settings.SetEnabled(LyricsSource.Lrclib, false);

        Assert.Single(settings.LyricsSources);
        Assert.True(settings.IsEnabled(LyricsSource.LrcRed));

        // Turning the last one off is ignored.
        settings.SetEnabled(LyricsSource.LrcRed, false);
        Assert.True(settings.IsEnabled(LyricsSource.LrcRed));
    }

    [Fact]
    public void TheServicesAreAskedInTheOrderTheyWereSaved()
    {
        var settings = new Settings
        {
            LyricsSourceOrder = [LyricsSource.Lrclib, LyricsSource.YouLyPlus, LyricsSource.BetterLyrics],
            DisabledLyricsSources = [LyricsSource.YouLyPlus],
        };

        Assert.Equal([LyricsSource.Lrclib, LyricsSource.BetterLyrics], settings.LyricsSources);
    }

    [Fact]
    public void AServiceAddedLaterJoinsTheEndOfTheOrder()
    {
        // A file saved before a service existed still asks for it.
        var file = Path.Combine(Fixtures.Scratch, $"settings-order-{Guid.NewGuid():N}.json");
        File.WriteAllText(file, """{ "lyricsSourceOrder": [ "Lrclib" ] }""");

        var settings = Settings.Load(file);

        // lrc.red takes the top slot for existing profiles; the saved order follows.
        Assert.Equal(4, settings.LyricsSourceOrder.Count);
        Assert.Equal(LyricsSource.LrcRed, settings.LyricsSourceOrder[0]);
        Assert.Equal(LyricsSource.Lrclib, settings.LyricsSourceOrder[1]);
    }

    [Fact]
    public void TheOldLyricsSizeBecomesAPointSize()
    {
        var file = Path.Combine(Fixtures.Scratch, $"settings-old-size-{Guid.NewGuid():N}.json");
        File.WriteAllText(file, """{ "lyricsSize": "Large" }""");

        var settings = Settings.Load(file);

        Assert.Equal(24, settings.LyricsFontSize);
        // The old name reads as nothing, so it is never written back.
        Assert.Null(settings.LegacyLyricsSize);
    }

    [Fact]
    public void TheWindowMaterialIsStoredByName()
    {
        var file = Path.Combine(Fixtures.Scratch, $"settings-material-{Guid.NewGuid():N}.json");
        File.WriteAllText(file, """{ "windowMaterial": "Acrylic" }""");

        var settings = Settings.Load(file);

        Assert.Equal(WindowMaterial.Acrylic, settings.WindowMaterial);
    }

    [Fact]
    public void AFileWithoutTheNewerChoicesTakesTheirDefaults()
    {
        var file = Path.Combine(Fixtures.Scratch, $"settings-older-{Guid.NewGuid():N}.json");
        File.WriteAllText(file, """{ "volume": 70 }""");

        var settings = Settings.Load(file);

        Assert.Equal(70, settings.Volume);
        Assert.True(settings.NormalizesVolume);
        Assert.True(settings.Crossfades);
        Assert.Equal(5, settings.CrossfadeSeconds);
        Assert.False(settings.SharesOnDiscord);
        Assert.Equal(28, settings.LyricsFontSize);
    }

    [Theory]
    [InlineData(0, 1)]
    [InlineData(40, 12)]
    [InlineData(6.4, 6)]
    [InlineData(double.NaN, 5)]
    public void TheOverlapStaysBetweenOneAndTwelveSeconds(double asked, double kept)
    {
        var settings = new Settings { CrossfadeSeconds = asked };

        Assert.Equal(kept, settings.CrossfadeSeconds);
    }

    [Fact]
    public void GlassLabStartsWithTheTunedGlassForEachTheme()
    {
        var settings = new Settings();

        // The dark set matches the tuned Liquid Glass look: punchy refraction,
        // a wider prism split and a tighter Fresnel falloff.
        Assert.Equal(26, settings.GlassDark.CornerRadius);
        Assert.Equal(3.5, settings.GlassDark.BlurRadius);
        Assert.Equal(98, settings.GlassDark.RefractionStrength);
        Assert.Equal(55, settings.GlassDark.GlassThickness);
        Assert.Equal(14, settings.GlassDark.BezelWidth);
        Assert.Equal(2.5, settings.GlassDark.RefractiveIndex);
        Assert.Equal(3.4, settings.GlassDark.DispersionStrength);
        Assert.Equal(1, settings.GlassDark.HighlightStrength);
        Assert.Equal(2.7, settings.GlassDark.HighlightSharpness);
        Assert.Equal(2.65, settings.GlassDark.SpecularWidth);
        Assert.Equal(0.29, settings.GlassDark.InnerShadowStrength);
        Assert.Equal(0.07, settings.GlassDark.TintRed);
        Assert.Equal(0.075, settings.GlassDark.TintGreen);
        Assert.Equal(0.095, settings.GlassDark.TintBlue);
        Assert.Equal(0.39, settings.GlassDark.TintOpacity);
        Assert.Equal(1.25, settings.GlassDark.Saturation);
        Assert.Equal(19, settings.GlassDark.RefFresnelRange);
        Assert.Equal(25, settings.GlassDark.RefFresnelFactor);
        Assert.Equal(6, settings.GlassDark.RefFresnelHardness);

        // The light set keeps the same layout with its own tuned values.
        Assert.Equal(29, settings.GlassLight.CornerRadius);
        Assert.Equal(3, settings.GlassLight.BlurRadius);
        Assert.Equal(42, settings.GlassLight.RefractionStrength);
        Assert.Equal(70, settings.GlassLight.GlassThickness);
        Assert.Equal(18, settings.GlassLight.BezelWidth);
        Assert.Equal(1.51, settings.GlassLight.RefractiveIndex);
        Assert.Equal(2.9, settings.GlassLight.DispersionStrength);
        Assert.Equal(0.9, settings.GlassLight.HighlightStrength);
        Assert.Equal(3.7, settings.GlassLight.HighlightSharpness);
        Assert.Equal(1.15, settings.GlassLight.SpecularWidth);
        Assert.Equal(0.18, settings.GlassLight.InnerShadowStrength);
        Assert.Equal(1, settings.GlassLight.TintRed);
        Assert.Equal(1, settings.GlassLight.TintGreen);
        Assert.Equal(1, settings.GlassLight.TintBlue);
        Assert.Equal(0.59, settings.GlassLight.TintOpacity);
        Assert.Equal(1.2, settings.GlassLight.Saturation);
        Assert.Equal(16, settings.GlassLight.RefFresnelRange);
        Assert.Equal(40, settings.GlassLight.RefFresnelFactor);
        Assert.Equal(30, settings.GlassLight.RefFresnelHardness);
    }

    [Fact]
    public void AFileWithoutGlassLabGetsTheTunedGlassAndOutOfRangeValuesAreClamped()
    {
        var older = Path.Combine(Fixtures.Scratch, $"settings-older-glass-{Guid.NewGuid():N}.json");
        File.WriteAllText(older, """{ "volume": 70 }""");

        var fromOlder = Settings.Load(older);
        Assert.Equal(70, fromOlder.Volume);
        Assert.Equal(3.4, fromOlder.GlassDark.DispersionStrength);
        Assert.Equal(2.9, fromOlder.GlassLight.DispersionStrength);

        var edited = Path.Combine(Fixtures.Scratch, $"settings-glass-range-{Guid.NewGuid():N}.json");
        File.WriteAllText(edited, """{ "glassDark": { "cornerRadius": 999, "blurRadius": -5, "tintOpacity": 2, "refractionStrength": 500 } }""");

        var fromEdited = Settings.Load(edited);
        Assert.Equal(58, fromEdited.GlassDark.CornerRadius);
        Assert.Equal(0, fromEdited.GlassDark.BlurRadius);
        Assert.Equal(1, fromEdited.GlassDark.TintOpacity);
        Assert.Equal(128, fromEdited.GlassDark.RefractionStrength);
        // What the file didn't mention keeps the dark theme's tuned default.
        Assert.Equal(1, fromEdited.GlassDark.HighlightStrength);
    }

    [Fact]
    public void GlassLabChoicesSurviveSerialization()
    {
        var settings = new Settings();
        settings.GlassDark.CornerRadius = 18;
        settings.GlassDark.BlurRadius = 7.5;
        settings.GlassDark.TintRed = 0.25;
        settings.GlassDark.TintGreen = 0.5;
        settings.GlassDark.TintBlue = 0.75;
        settings.GlassDark.RefFresnelFactor = 60;
        settings.GlassLight.DispersionStrength = 2.4;
        settings.GlassLight.InnerShadowStrength = 0.4;

        var text = System.Text.Json.JsonSerializer.Serialize(settings);
        var back = System.Text.Json.JsonSerializer.Deserialize<Settings>(text);

        Assert.NotNull(back);
        Assert.Equal(18, back!.GlassDark.CornerRadius);
        Assert.Equal(7.5, back.GlassDark.BlurRadius);
        Assert.Equal(0.25, back.GlassDark.TintRed);
        Assert.Equal(0.5, back.GlassDark.TintGreen);
        Assert.Equal(0.75, back.GlassDark.TintBlue);
        Assert.Equal(60, back.GlassDark.RefFresnelFactor);
        Assert.Equal(2.4, back.GlassLight.DispersionStrength);
        Assert.Equal(0.4, back.GlassLight.InnerShadowStrength);
    }

    [Fact]
    public void GlassLabValuesStayInsideTheBrushRange()
    {
        var glass = new GlassSettings
        {
            CornerRadius = 999,
            BezelWidth = 0,
            RefractiveIndex = 9,
            TintRed = -1,
            TintOpacity = 2,
            RefFresnelFactor = 150,
            RefFresnelHardness = double.NaN,
            Saturation = -3,
        };

        glass.Normalize();

        Assert.Equal(58, glass.CornerRadius);
        Assert.Equal(1, glass.BezelWidth);
        Assert.Equal(3.5, glass.RefractiveIndex);
        Assert.Equal(0, glass.TintRed);
        Assert.Equal(1, glass.TintOpacity);
        Assert.Equal(100, glass.RefFresnelFactor);
        Assert.Equal(6, glass.RefFresnelHardness);
        Assert.Equal(0, glass.Saturation);
    }

    [Fact]
    public void TheOlderDarkIconMovesToLiquidGlassAndOtherChoicesStay()
    {
        var file = Path.Combine(Fixtures.Scratch, $"settings-legacy-icon-{Guid.NewGuid():N}.json");
        File.WriteAllText(file, """{ "appIconWindow": "default-dark", "appIconTray": "monochrome" }""");

        var settings = Settings.Load(file);

        Assert.Equal("default-liquid", settings.AppIconWindow);
        Assert.Equal("monochrome", settings.AppIconTray);
        Assert.Equal("default-liquid", settings.AppIconTitleBar);
        Assert.Equal("default-liquid", settings.AppIconMiniPlayer);
    }
}
