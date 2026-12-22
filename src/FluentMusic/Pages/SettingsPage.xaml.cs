using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Threading.Tasks;
using FluentMusic.Core;
using FluentMusic.Helpers;
using FluentMusic.Interop;
using FluentMusic.Services;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.Navigation;
using Windows.Storage.Pickers;

namespace FluentMusic.Pages;

/// <summary>
/// The settings, in the groups the Mac's settings page uses: what plays,
/// where the lyrics come from, how they look, what is remembered, what is kept on disk,
/// what is connected, and what this is.
///
/// Every control here is wired to something that works: there is no switch that
/// pretends. The ones the family has and Windows has not yet (profiles, videos)
/// are not here until they are.
/// </summary>
public sealed partial class SettingsPage : Page
{
    private readonly Style _cardStyle;
    private readonly Style _rowStyle;
    private readonly Style _dividerStyle;
    private bool _loaded;
    private Brush? _highlightBrush;
    private string _activeCategory = "appearance";
    private bool _categorySyncing;

    private readonly List<GlassSliderRow> _glassRows = [];
    private bool _glassLoading;
    private bool _glassDirty;
    private bool _syncingUpdates;
    private DispatcherQueueTimer? _glassSaveTimer;
    private Border? _glassTintSwatch;
    private TextBlock? _glassTintValue;
    private ColorPicker? _glassTintPicker;
    private List<IconChoice>? _iconChoices;

    public SettingsPage()
    {
        InitializeComponent();
        _cardStyle = (Style)Resources["SettingsCard"];
        _rowStyle = (Style)Resources["SettingsRow"];
        _dividerStyle = (Style)Resources["SettingsDivider"];
        BuildGlassLab();
        ActualThemeChanged += OnSettingsActualThemeChanged;
    }

    protected override void OnNavigatedTo(NavigationEventArgs e)
    {
        base.OnNavigatedTo(e);
        Load();
        EnergySaver.Changed += OnEnergySaverChanged;
        App.Library.Changed += OnLibraryChanged;
        App.Downloads.Changed += OnDownloadsChanged;
        App.LastFm.Changed += OnLastFmChanged;
        App.Discord.Changed += OnDiscordChanged;
        App.Account.Changed += OnAccountChanged;
        App.Updates.Changed += OnUpdatesChanged;
    }

    protected override void OnNavigatedFrom(NavigationEventArgs e)
    {
        base.OnNavigatedFrom(e);
        FlushGlassSave();
        EnergySaver.Changed -= OnEnergySaverChanged;
        App.Library.Changed -= OnLibraryChanged;
        App.Downloads.Changed -= OnDownloadsChanged;
        App.LastFm.Changed -= OnLastFmChanged;
        App.Discord.Changed -= OnDiscordChanged;
        App.Account.Changed -= OnAccountChanged;
        App.Updates.Changed -= OnUpdatesChanged;
    }

    private void OnDiscordChanged() => DispatcherQueue.TryEnqueue(RefreshDiscord);

    private void OnAccountChanged() => DispatcherQueue.TryEnqueue(RefreshYouTube);

    private void OnLibraryChanged() => DispatcherQueue.TryEnqueue(RefreshSuggestLess);

    private void OnDownloadsChanged() => DispatcherQueue.TryEnqueue(RefreshDownloads);

    private void OnLastFmChanged() => DispatcherQueue.TryEnqueue(RefreshLastFm);

    private void OnUpdatesChanged() => DispatcherQueue.TryEnqueue(RefreshUpdates);

    /// <summary>Puts the listener's choices into the controls.</summary>
    private void Load()
    {
        var settings = App.Settings;
        _loaded = false;

        AutoplaySwitch.IsOn = settings.Autoplay;
        VideosSwitch.IsOn = settings.ShowsVideos;
        VideoAutoplaySwitch.IsOn = settings.AutoplaysVideos;
        VideoQualityBox.ItemsSource = VideoQualityChoices.Select(q => q == 0 ? "Auto" : $"{q}p").ToArray();
        VideoQualityBox.SelectedIndex = Math.Max(0, Array.IndexOf(VideoQualityChoices, settings.VideoQuality));
        NormalizeSwitch.IsOn = settings.NormalizesVolume;
        LosslessDownloadsSwitch.IsOn = settings.UsesLosslessServer;
        RefreshLosslessServer();
        GlobalContentSwitch.IsOn = settings.ShowsGlobalContent;
        CrossfadeSwitch.IsOn = settings.Crossfades;
        CrossfadeSlider.Value = settings.CrossfadeSeconds;
        CrossfadeSlider.IsEnabled = settings.Crossfades;
        CrossfadeValue.Text = $"{settings.CrossfadeSeconds:F0} s";
        SkipButtonsSwitch.IsOn = settings.ShowsSkipButtons;

        SkipBox.Items.Clear();
        foreach (var seconds in Settings.SkipIntervals)
        {
            SkipBox.Items.Add($"{seconds} seconds");
        }

        SkipBox.SelectedIndex = Array.IndexOf(Settings.SkipIntervals, settings.SkipSeconds);

        CloseToTraySwitch.IsOn = settings.CloseToTray;
        OpenAtLoginSwitch.IsOn = Startup.IsEnabled;
        NotificationsSwitch.IsOn = settings.ShowsSongNotifications;
        RefreshEnergySaver();

        LrcRedSwitch.IsOn = settings.IsEnabled(LyricsSource.LrcRed);
        YouLyPlusSwitch.IsOn = settings.IsEnabled(LyricsSource.YouLyPlus);
        BetterLyricsSwitch.IsOn = settings.IsEnabled(LyricsSource.BetterLyrics);
        LrclibSwitch.IsOn = settings.IsEnabled(LyricsSource.Lrclib);

        WordMotionSwitch.IsOn = settings.LyricsMotion;
        BackingVocalsSwitch.IsOn = settings.ShowsBackingVocals;
        DuetSidesSwitch.IsOn = settings.DuetSides;
        AnimatedBackgroundSwitch.IsOn = settings.AnimatesPlayerBackground;
        KeepHistorySwitch.IsOn = settings.SavesListeningHistory;
        KeepSearchHistorySwitch.IsOn = settings.SavesSearchHistory;
        YouTubeLibrarySwitch.IsOn = settings.SyncsYouTubeLibrary;
        YouTubePlaysSwitch.IsOn = settings.SendsPlaysToYouTube;

        LyricsSizeSlider.Value = settings.LyricsFontSize;
        LyricsSizeValue.Text = $"{settings.LyricsFontSize:F0}";

        ThemeBox.Items.Clear();
        foreach (var theme in Enum.GetValues<Theme>())
        {
            ThemeBox.Items.Add(ThemeLabel(theme));
        }

        ThemeBox.SelectedIndex = Array.IndexOf(Enum.GetValues<Theme>(), settings.Theme);

        WindowMaterialBox.Items.Clear();
        foreach (var material in Enum.GetValues<WindowMaterial>())
        {
            WindowMaterialBox.Items.Add(MaterialLabel(material));
        }

        WindowMaterialBox.SelectedIndex = Array.IndexOf(Enum.GetValues<WindowMaterial>(), settings.WindowMaterial);
        PopulateIconBoxes(settings);

        CacheLimitBox.Items.Clear();
        foreach (var limit in Enum.GetValues<CacheLimit>())
        {
            CacheLimitBox.Items.Add(Size((long)limit));
        }

        // The cache limit's values are byte counts, so the row is found by its place
        // in the list, not by its number.
        CacheLimitBox.SelectedIndex = Array.IndexOf(Enum.GetValues<CacheLimit>(), settings.CacheLimit);

        var version = Assembly.GetExecutingAssembly().GetName().Version;
        VersionText.Text = $"FluentMusic {version?.ToString(3) ?? "0.1.0"}";
        AutoUpdateSwitch.IsOn = settings.ChecksForUpdates;

        AndroidImportText.Text = AndroidImport.Explanation;

        _loaded = true;
        ApplyGlassLabValues();
        SyncCategorySelection();
        RefreshUpdates();
        RefreshStorage();
        RefreshDownloads();
        RefreshSuggestLess();
        RefreshLastFm();
        RefreshDiscord();
        RefreshYouTube();
        ApplySettingsSearch();
    }

    // MARK: categories

    /// <summary>Keeps the right-hand rail showing exactly the active category. The rail's
    /// ListView selection is mirrored here and each row's glyph/label is switched in the
    /// same pass, with the guard on so SelectionChanged does not re-run the search.</summary>
    private void SyncCategorySelection()
    {
        if (CategoriesList is null)
        {
            return;
        }

        _categorySyncing = true;
        try
        {
            ListViewItem? selected = null;
            foreach (var item in CategoryItems())
            {
                var isActive = string.Equals(item.Tag as string, _activeCategory, StringComparison.Ordinal);
                StyleCategoryItem(item, isActive);
                if (isActive)
                {
                    selected = item;
                }
            }

            if (!ReferenceEquals(CategoriesList.SelectedItem, selected))
            {
                CategoriesList.SelectedItem = selected;
            }
        }
        finally
        {
            _categorySyncing = false;
        }
    }

    private IEnumerable<ListViewItem> CategoryItems()
    {
        foreach (var item in CategoriesList.Items)
        {
            if (item is ListViewItem listItem)
            {
                yield return listItem;
            }
        }
    }

    /// <summary>Swaps a rail row's grey Cupertino glyph for its accent copy when selected
    /// and brightens the label, matching the pink active icon on a soft pill.</summary>
    private static void StyleCategoryItem(ListViewItem item, bool isActive)
    {
        if (item.Content is not StackPanel { Children.Count: >= 2 } row ||
            row.Children[0] is not Grid { Children.Count: >= 2 } icons ||
            row.Children[1] is not TextBlock label)
        {
            return;
        }

        icons.Children[0].Visibility = isActive ? Visibility.Collapsed : Visibility.Visible;
        icons.Children[1].Visibility = isActive ? Visibility.Visible : Visibility.Collapsed;
        label.Opacity = isActive ? 1.0 : 0.86;
    }

    private void OnCategorySelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_categorySyncing)
        {
            return;
        }

        if (CategoriesList.SelectedItem is not ListViewItem { Tag: string category })
        {
            // A category is always active; restore the previous row if selection clears.
            SyncCategorySelection();
            return;
        }

        _activeCategory = category;
        SyncCategorySelection();
        if (SettingsSearch.Text.Length > 0)
        {
            SettingsSearch.Text = "";
        }

        ApplySettingsSearch();
        SettingsScroll?.ChangeView(null, 0, null, true);
    }

    // MARK: search

    private void OnSettingsSearchChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        if (SettingsRoot is null)
        {
            return;
        }

        ApplySettingsSearch();
        // Results start at the top, the way Windows Settings search does, instead of
        // leaving the page wherever it happened to be scrolled.
        SettingsScroll?.ChangeView(null, 0, null, true);
    }

    private void OnClearSettingsSearchClick(object sender, RoutedEventArgs e)
    {
        SettingsSearch.Text = "";
        ApplySettingsSearch();
        SettingsSearch.Focus(FocusState.Programmatic);
    }

    /// <summary>
    /// Filters the page the way Windows Settings does: a row stays when its title or
    /// description matches, a section whose title matches keeps all its rows, and the
    /// matching letters are highlighted. Cards and dividers close up around the rest.
    /// </summary>
    private void ApplySettingsSearch()
    {
        // The box can raise TextChanged while the page is still being built.
        if (_cardStyle is null)
        {
            return;
        }

        var query = SettingsSearch.Text?.Trim() ?? "";
        ClearHighlights(SettingsRoot);

        if (query.Length == 0)
        {
            // With no search the page shows the category chosen in the right rail.
            foreach (var section in IndexSections())
            {
                var inCategory = string.Equals(section.Category, _activeCategory, StringComparison.Ordinal);
                section.Header.Visibility = inCategory ? Visibility.Visible : Visibility.Collapsed;
                section.Card.Visibility = inCategory ? Visibility.Visible : Visibility.Collapsed;
                foreach (var row in section.Rows)
                {
                    row.Visibility = Visibility.Visible;
                }

                UpdateDividers(section.Card);
            }

            NoResults.Visibility = Visibility.Collapsed;
            return;
        }

        var found = false;
        foreach (var section in IndexSections())
        {
            // Only the section's title opens it whole. Its explanatory text is prose:
            // matching it as a subsequence ("volume" in "The services the lyrics are
            // asked for...") would keep a section whose settings have nothing to do
            // with the query, and light up scattered letters while doing it.
            var headerMatch = FuzzySearch.Match(section.Header.Text, query) is not null;
            var wholeSection = headerMatch;
            var anyRow = false;
            foreach (var row in section.Rows)
            {
                var visible = wholeSection || RowMatches(row, query);
                row.Visibility = visible ? Visibility.Visible : Visibility.Collapsed;
                anyRow |= visible;
            }

            UpdateDividers(section.Card);
            var visibleSection = anyRow || (wholeSection && section.Rows.Count == 0);
            section.Header.Visibility = visibleSection ? Visibility.Visible : Visibility.Collapsed;
            section.Card.Visibility = visibleSection ? Visibility.Visible : Visibility.Collapsed;
            found |= visibleSection;

            if (!visibleSection)
            {
                continue;
            }

            if (headerMatch)
            {
                Highlight(section.Header, query);
            }

            foreach (var row in section.Rows)
            {
                if (row.Visibility == Visibility.Visible)
                {
                    HighlightRow(row, query);
                }
            }
        }

        NoResults.Visibility = found ? Visibility.Collapsed : Visibility.Visible;
        if (!found)
        {
            NoResultsTitle.Text = $"No results for \u201c{query}\u201d";
        }
    }

    /// <summary>The page's sections, in the order the XAML declares them.</summary>
    private List<SectionIndex> IndexSections()
    {
        var sections = new List<SectionIndex>();
        TextBlock? header = null;
        foreach (var child in SettingsRoot.Children)
        {
            if (child is TextBlock { Tag: "section" } title)
            {
                header = title;
                continue;
            }

            if (header is null || child is not Border card || card.Style != _cardStyle)
            {
                continue;
            }

            var rows = new List<Grid>();
            CollectRows(card, rows);
            sections.Add(new SectionIndex(header, card, rows, card.Tag as string ?? ""));
            header = null;
        }

        return sections;
    }

    /// <summary>Rows are the grids the page uses for a setting. A card's other text is
    /// explanatory prose and does not take part in the search.</summary>
    private void CollectRows(DependencyObject node, List<Grid> rows)
    {
        if (node is Grid grid && IsRow(grid))
        {
            rows.Add(grid);
            return;
        }

        if (node is Panel panel)
        {
            foreach (var child in panel.Children)
            {
                CollectRows(child, rows);
            }

            return;
        }

        if (node is Border border && border.Child is { } content)
        {
            CollectRows(content, rows);
        }
    }

    /// <summary>A divider is only shown when there are visible rows on both sides of it,
    /// so a card closes up cleanly when its rows are filtered out.</summary>
    private void UpdateDividers(DependencyObject node)
    {
        if (node is Grid grid && IsRow(grid))
        {
            return;
        }

        if (node is Panel panel)
        {
            for (var i = 0; i < panel.Children.Count; i++)
            {
                if (panel.Children[i] is not Border divider || !IsDivider(divider))
                {
                    continue;
                }

                var before = NeighborRow(panel, i, -1);
                var after = NeighborRow(panel, i, 1);
                var beforeShown = before is null || before.Visibility == Visibility.Visible;
                var afterShown = after is null || after.Visibility == Visibility.Visible;
                divider.Visibility = beforeShown && afterShown && (before is not null || after is not null)
                    ? Visibility.Visible
                    : Visibility.Collapsed;
            }

            foreach (var child in panel.Children)
            {
                UpdateDividers(child);
            }

            return;
        }

        if (node is Border border && border.Child is { } content)
        {
            UpdateDividers(content);
        }
    }

    private Grid? NeighborRow(Panel panel, int index, int direction)
    {
        for (var i = index + direction; i >= 0 && i < panel.Children.Count; i += direction)
        {
            if (panel.Children[i] is Grid row && IsRow(row))
            {
                return row;
            }
        }

        return null;
    }

    private bool IsRow(Grid row) => row.Style == _rowStyle;

    private bool IsDivider(Border divider) => divider.Style == _dividerStyle;

    private static bool RowMatches(Grid row, string query)
    {
        var blocks = new List<TextBlock>();
        var pieces = new List<string>();
        CollectRowText(row, blocks, pieces);
        return FuzzySearch.Match(string.Join("\n", pieces), query) is not null;
    }

    /// <summary>The text a row shows: its labels and descriptions, plus a button's label
    /// and the chosen value of a combo. Control templates are not walked, so a switch's
    /// internal "On"/"Off" text never matches.</summary>
    private static void CollectRowText(DependencyObject node, List<TextBlock> blocks, List<string> pieces)
    {
        if (node is TextBlock text)
        {
            blocks.Add(text);
            if (!string.IsNullOrWhiteSpace(text.Text))
            {
                pieces.Add(text.Text);
            }

            return;
        }

        if (node is ButtonBase button)
        {
            if (button.Content is string label && !string.IsNullOrWhiteSpace(label))
            {
                pieces.Add(label);
            }

            return;
        }

        if (node is ComboBox combo)
        {
            if (combo.SelectedItem is string selected && !string.IsNullOrWhiteSpace(selected))
            {
                pieces.Add(selected);
            }

            return;
        }

        if (node is Control)
        {
            return;
        }

        if (node is Panel panel)
        {
            foreach (var child in panel.Children)
            {
                CollectRowText(child, blocks, pieces);
            }

            return;
        }

        if (node is Border border && border.Child is { } content)
        {
            CollectRowText(content, blocks, pieces);
        }
    }

    private void HighlightRow(Grid row, string query)
    {
        var blocks = new List<TextBlock>();
        var pieces = new List<string>();
        CollectRowText(row, blocks, pieces);
        foreach (var block in blocks)
        {
            Highlight(block, query);
        }
    }

    private void Highlight(TextBlock block, string query)
    {
        block.TextHighlighters.Clear();
        var ranges = RangesFor(block.Text, query);
        if (ranges.Count == 0)
        {
            return;
        }

        var highlighter = new TextHighlighter { Background = HighlightBrush() };
        foreach (var range in ranges)
        {
            highlighter.Ranges.Add(new TextRange
            {
                StartIndex = range.Start,
                Length = range.Length,
            });
        }

        block.TextHighlighters.Add(highlighter);
    }

    /// <summary>Each word is highlighted where it matches, even when the other words in
    /// the query matched a different part of the row.</summary>
    private static List<SearchRange> RangesFor(string? text, string query)
    {
        var ranges = new List<SearchRange>();
        if (string.IsNullOrEmpty(text))
        {
            return ranges;
        }

        foreach (var word in query.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            if (FuzzySearch.Match(text, word) is { } match)
            {
                ranges.AddRange(match.Ranges);
            }
        }

        ranges.Sort((left, right) => left.Start.CompareTo(right.Start));
        var merged = new List<SearchRange>(ranges.Count);
        foreach (var range in ranges)
        {
            if (merged.Count > 0 && range.Start <= merged[^1].Start + merged[^1].Length)
            {
                var last = merged[^1];
                merged[^1] = last with
                {
                    Length = Math.Max(last.Start + last.Length, range.Start + range.Length) - last.Start,
                };
            }
            else
            {
                merged.Add(range);
            }
        }

        return merged;
    }

    private Brush HighlightBrush()
    {
        if (_highlightBrush is not null)
        {
            return _highlightBrush;
        }

        var accent = Application.Current.Resources["SystemAccentColor"] is Windows.UI.Color color
            ? color
            : Windows.UI.Color.FromArgb(0xFF, 0x00, 0x78, 0xD4);
        _highlightBrush = new SolidColorBrush(Windows.UI.Color.FromArgb(0x4D, accent.R, accent.G, accent.B));
        return _highlightBrush;
    }

    private static void ClearHighlights(DependencyObject node)
    {
        if (node is TextBlock block)
        {
            block.TextHighlighters.Clear();
        }

        var count = VisualTreeHelper.GetChildrenCount(node);
        for (var i = 0; i < count; i++)
        {
            ClearHighlights(VisualTreeHelper.GetChild(node, i));
        }
    }

    private sealed record SectionIndex(TextBlock Header, Border Card, List<Grid> Rows, string Category);

    private static string ThemeLabel(Theme theme) => theme switch
    {
        Theme.Light => "Light",
        Theme.Dark => "Dark",
        _ => "Automatic",
    };

    private static string MaterialLabel(WindowMaterial material) => material switch
    {
        WindowMaterial.MicaAlt => "Mica Alt",
        WindowMaterial.Acrylic => "Desktop Acrylic",
        WindowMaterial.MicaAcrylic => "Mica + Acrylic",
        _ => "Mica",
    };

    private static string Size(long bytes) => Format.Bytes(bytes);

    // MARK: videos

    private static readonly int[] VideoQualityChoices = [0, 1080, 720, 480, 360, 240, 144];

    private void OnVideosToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded || VideosSwitch.IsOn == App.Settings.ShowsVideos) return;
        App.Settings.Update(s => s.ShowsVideos = VideosSwitch.IsOn);
    }

    private void OnVideoAutoplayToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.AutoplaysVideos = VideoAutoplaySwitch.IsOn);
    }

    private void OnVideoQualityChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!_loaded || VideoQualityBox.SelectedIndex < 0) return;
        App.Settings.Update(s => s.VideoQuality = VideoQualityChoices[VideoQualityBox.SelectedIndex]);
    }

    // MARK: playback

    private void OnAutoplayToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        // SetAutoplay saves the choice and lets the queue follow it (and top up).
        Playback.PlaybackService.Instance.SetAutoplay(AutoplaySwitch.IsOn);
    }

    private void OnNormalizeToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.NormalizesVolume = NormalizeSwitch.IsOn);
    }

    private async void OnLosslessDownloadsToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        var on = LosslessDownloadsSwitch.IsOn;

        // Turning it on with no server yet asks for one; backing out leaves it off.
        if (on && string.IsNullOrWhiteSpace(App.Settings.LosslessServerUrl)
            && !await AskLosslessServerAsync())
        {
            _loaded = false;
            LosslessDownloadsSwitch.IsOn = false;
            _loaded = true;
            return;
        }

        App.Settings.Update(s => s.LosslessDownloads = on);
        RefreshLosslessServer();
    }

    private async void OnLosslessServerClick(object sender, RoutedEventArgs e)
    {
        if (await AskLosslessServerAsync())
        {
            RefreshLosslessServer();
        }
    }

    /// <summary>Asks for the server's address and secret; true when they were saved.</summary>
    private async Task<bool> AskLosslessServerAsync()
    {
        var server = await Dialogs.AskLosslessServerAsync(
            App.Settings.LosslessServerUrl, App.Settings.LosslessServerSecret);
        if (server is not { } chosen)
        {
            return false;
        }

        App.Settings.Update(s =>
        {
            s.LosslessServerUrl = chosen.Url;
            s.LosslessServerSecret = chosen.Secret.Length > 0 ? chosen.Secret : null;
        });
        RefreshLosslessServer();
        return true;
    }

    private void RefreshLosslessServer()
    {
        var url = App.Settings.LosslessServerUrl;
        var hasServer = !string.IsNullOrWhiteSpace(url);
        LosslessServerText.Text = hasServer && Uri.TryCreate(url, UriKind.Absolute, out var uri)
            ? (App.Settings.LosslessServerSecret is { Length: > 0 } ? $"{uri.Host}, signed" : uri.Host)
            : "Not set up. Lossless downloads need the address of a server to take them from.";
        LosslessServerButton.Content = hasServer ? "Change…" : "Set up…";
        AutomationProperties.SetName(LosslessServerButton,
            hasServer ? "Change lossless server" : "Set up lossless server");
    }

    private void OnGlobalContentToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.ShowsGlobalContent = GlobalContentSwitch.IsOn);
    }

    private void OnCrossfadeToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        CrossfadeSlider.IsEnabled = CrossfadeSwitch.IsOn;
        App.Settings.Update(s => s.Crossfades = CrossfadeSwitch.IsOn);
    }

    private void OnCrossfadeLengthChanged(object sender, RangeBaseValueChangedEventArgs e)
    {
        // Minimum="1" in the XAML moves the value while the page is still being built.
        if (CrossfadeValue is null) return;
        var seconds = Math.Round(e.NewValue);
        CrossfadeValue.Text = $"{seconds:F0} s";
        if (!_loaded || seconds == App.Settings.CrossfadeSeconds) return;
        App.Settings.Update(s => s.CrossfadeSeconds = seconds);
    }

    private void OnCloseToTrayToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.SetCloseToTray(CloseToTraySwitch.IsOn);
    }

    private void OnNotificationsToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.ShowsSongNotifications = NotificationsSwitch.IsOn);
    }

    private void OnEnergySaverChanged() => RefreshEnergySaver();

    private void RefreshEnergySaver()
    {
        EnergySaverText.Text = EnergySaver.IsOn ? "On" : "Off";
        ApplySettingsSearch();
    }

    private void OnEnergySaverSettingsClick(object sender, RoutedEventArgs e)
    {
        try
        {
            Process.Start(new ProcessStartInfo("ms-settings:batterysaver") { UseShellExecute = true });
        }
        catch (Exception)
        {
            // A locked-down Settings app is not a reason to fail the page.
        }
    }

    private void OnSkipButtonsToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.ShowsSkipButtons = SkipButtonsSwitch.IsOn);
    }

    private void OnSkipChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!_loaded || SkipBox.SelectedIndex < 0) return;
        var seconds = Settings.SkipIntervals[SkipBox.SelectedIndex];
        App.Settings.Update(s => s.SkipSeconds = seconds);
    }

    // MARK: Windows

    private void OnOpenAtLoginToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        var on = OpenAtLoginSwitch.IsOn;
        if (!Startup.Apply(on))
        {
            Notice("Windows wouldn't accept the login setting.");
            Load();
            return;
        }

        App.Settings.Update(s => s.OpenAtLogin = on);
    }

    private void OnChooseOutputClick(object sender, RoutedEventArgs e) =>
        AudioOutputMenu.Show(OutputSettingsButton);

    // MARK: lyrics

    private void OnSourceToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s =>
        {
            s.SetEnabled(LyricsSource.LrcRed, LrcRedSwitch.IsOn);
            s.SetEnabled(LyricsSource.YouLyPlus, YouLyPlusSwitch.IsOn);
            s.SetEnabled(LyricsSource.BetterLyrics, BetterLyricsSwitch.IsOn);
            s.SetEnabled(LyricsSource.Lrclib, LrclibSwitch.IsOn);
        });

        // The last service cannot be turned off, so the switch goes back where it was.
        LyricsService.Forget();
        Load();
    }

    private void OnWordMotionToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.LyricsMotion = WordMotionSwitch.IsOn);
    }

    private void OnBackingVocalsToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.ShowsBackingVocals = BackingVocalsSwitch.IsOn);
    }

    private void OnDuetSidesToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.DuetSides = DuetSidesSwitch.IsOn);
    }

    private void OnLyricsSizeChanged(object sender, RangeBaseValueChangedEventArgs e)
    {
        if (!_loaded) return;
        var size = Math.Round(e.NewValue);
        LyricsSizeValue.Text = $"{size:F0}";
        App.Settings.Update(s => s.LyricsFontSize = size);
    }

    private void OnRelookLyricsClick(object sender, RoutedEventArgs e)
    {
        LyricsService.Forget();
        Notice("The lyrics will be looked up again.");
    }

    // MARK: display

    private void OnThemeChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!_loaded || ThemeBox.SelectedIndex < 0) return;
        var theme = Enum.GetValues<Theme>()[ThemeBox.SelectedIndex];
        App.Settings.Update(s => s.Theme = theme);
        ShellChrome.ApplyTheme();
        ApplyGlassLabValues();
        App.Shell?.ApplyCapsuleGlassSettings();
    }

    private void OnWindowMaterialChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!_loaded || WindowMaterialBox.SelectedIndex < 0) return;
        var material = Enum.GetValues<WindowMaterial>()[WindowMaterialBox.SelectedIndex];
        if (material == App.Settings.WindowMaterial) return;
        App.Settings.Update(s => s.WindowMaterial = material);
        ShellChrome.ApplyMaterial();
    }

    private void OnAnimatedBackgroundToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.AnimatesPlayerBackground = AnimatedBackgroundSwitch.IsOn);
    }

    // MARK: app icons

    /// <summary>A picker row: the entry's id for saving and the preview the picker shows.</summary>
    public sealed class IconChoice
    {
        public required string Id { get; init; }
        public required string Name { get; init; }
        public required BitmapImage Preview { get; init; }
    }

    /// <summary>Fills the four icon pickers from the bundled catalogue and selects the saved
    /// style for each place. Runs with <see cref="_loaded"/> off, so selection changes made
    /// here do not write back to the settings file.</summary>
    private void PopulateIconBoxes(Settings settings)
    {
        _iconChoices ??= AppIcons.Styles.Select(style => new IconChoice
        {
            Id = style.Id,
            Name = style.Name,
            Preview = new BitmapImage(new Uri(style.PngUri)),
        }).ToList();

        SetIconBox(IconWindowBox, settings.AppIconWindow);
        SetIconBox(IconTrayBox, settings.AppIconTray);
        SetIconBox(IconTitleBarBox, settings.AppIconTitleBar);
        SetIconBox(IconMiniPlayerBox, settings.AppIconMiniPlayer);
    }

    private void SetIconBox(ComboBox box, string? id)
    {
        var choices = _iconChoices;
        if (choices is null)
        {
            return;
        }

        box.ItemsSource ??= choices;
        var resolved = AppIcons.Resolve(id).Id;
        box.SelectedIndex = Math.Max(0, choices.FindIndex(choice => choice.Id == resolved));
    }

    private void OnIconWindowChanged(object sender, SelectionChangedEventArgs e) =>
        SaveIconChoice(IconWindowBox, (settings, id) => settings.AppIconWindow = id);

    private void OnIconTrayChanged(object sender, SelectionChangedEventArgs e) =>
        SaveIconChoice(IconTrayBox, (settings, id) => settings.AppIconTray = id);

    private void OnIconTitleBarChanged(object sender, SelectionChangedEventArgs e) =>
        SaveIconChoice(IconTitleBarBox, (settings, id) => settings.AppIconTitleBar = id);

    private void OnIconMiniPlayerChanged(object sender, SelectionChangedEventArgs e) =>
        SaveIconChoice(IconMiniPlayerBox, (settings, id) => settings.AppIconMiniPlayer = id);

    private void SaveIconChoice(ComboBox box, Action<Settings, string> apply)
    {
        if (!_loaded || box.SelectedItem is not IconChoice choice)
        {
            return;
        }

        App.Settings.Update(settings => apply(settings, choice.Id));
    }

    // MARK: glass lab

    private sealed class GlassSliderRow
    {
        public required Slider Slider { get; init; }
        public required TextBlock Value { get; init; }
        public required Func<GlassSettings, double> Get { get; init; }
        public required Action<GlassSettings, double> Set { get; init; }
    }

    /// <summary>Builds the Glass Lab rows once; Load fills them from the active theme's
    /// values, and each slider writes straight back to that theme's <see cref="GlassSettings"/>.</summary>
    private void BuildGlassLab()
    {
        var rows = GlassLabRows;
        AddGlassSliderRow(rows, "Corner radius",
            "How round the capsule's corners are; 29 is the full stadium on a 58 px bar.",
            0, 58, 1, g => g.CornerRadius, (g, v) => g.CornerRadius = v);
        AddGlassSliderRow(rows, "Blur radius",
            "Softens the page seen through the glass.",
            0, 16, 0.5, g => g.BlurRadius, (g, v) => g.BlurRadius = v);
        AddGlassSliderRow(rows, "Refraction strength",
            "How far the glass bends the page behind it.",
            0, 128, 1, g => g.RefractionStrength, (g, v) => g.RefractionStrength = v);
        AddGlassSliderRow(rows, "Thickness",
            "Depth of the glass edge; thicker glass bends more of what's behind.",
            20, 160, 1, g => g.GlassThickness, (g, v) => g.GlassThickness = v);
        AddGlassSliderRow(rows, "Bezel width",
            "Width of the curved rim around the glass.",
            1, 48, 1, g => g.BezelWidth, (g, v) => g.BezelWidth = v);
        AddGlassSliderRow(rows, "Refractive index",
            "How strongly the glass refracts; 1.42 matches common glass.",
            1, 2.5, 0.01, g => g.RefractiveIndex, (g, v) => g.RefractiveIndex = v);
        AddGlassSliderRow(rows, "Dispersion strength",
            "Splits colours along the rim like a prism.",
            0, 8, 0.1, g => g.DispersionStrength, (g, v) => g.DispersionStrength = v);
        AddGlassSliderRow(rows, "Highlight strength",
            "Brightness of the specular highlight along the edge.",
            0, 4, 0.05, g => g.HighlightStrength, (g, v) => g.HighlightStrength = v);
        AddGlassSliderRow(rows, "Sharpness",
            "How tight the highlight edge stays.",
            0.25, 8, 0.05, g => g.HighlightSharpness, (g, v) => g.HighlightSharpness = v);
        AddGlassSliderRow(rows, "Specular width",
            "How wide the specular rim reaches into the glass.",
            0.25, 8, 0.05, g => g.SpecularWidth, (g, v) => g.SpecularWidth = v);
        AddGlassSliderRow(rows, "Shadow strength",
            "Darkening just inside the rim for depth.",
            0, 1, 0.01, g => g.InnerShadowStrength, (g, v) => g.InnerShadowStrength = v);
        AddGlassTintRow(rows);
        AddGlassSliderRow(rows, "Alpha",
            "Opacity of the tint; lower lets more of the page through.",
            0, 1, 0.01, g => g.TintOpacity, (g, v) => g.TintOpacity = v);
        AddGlassSliderRow(rows, "Saturation",
            "Boosts the colours of what shows through the glass.",
            0, 3, 0.05, g => g.Saturation, (g, v) => g.Saturation = v);
        AddGlassSliderRow(rows, "Ref Fresnel range",
            "How far the Fresnel edge glow reaches from the rim.",
            0, 100, 1, g => g.RefFresnelRange, (g, v) => g.RefFresnelRange = v);
        AddGlassSliderRow(rows, "Ref Fresnel factor",
            "Strength of the Fresnel edge glow.",
            0, 100, 1, g => g.RefFresnelFactor, (g, v) => g.RefFresnelFactor = v);
        AddGlassSliderRow(rows, "Ref Fresnel hardness",
            "How sharply the Fresnel edge glow falls off.",
            0, 100, 1, g => g.RefFresnelHardness, (g, v) => g.RefFresnelHardness = v);
    }

    private void AddGlassSliderRow(Panel parent, string title, string detail, double minimum, double maximum,
        double step, Func<GlassSettings, double> get, Action<GlassSettings, double> set)
    {
        var row = NewGlassRow(title, detail);

        var slider = new Slider
        {
            Width = 190,
            Minimum = minimum,
            Maximum = maximum,
            StepFrequency = step,
            SnapsTo = SliderSnapsTo.StepValues,
            VerticalAlignment = VerticalAlignment.Center,
        };
        AutomationProperties.SetName(slider, title);

        var value = new TextBlock
        {
            Width = 46,
            TextAlignment = TextAlignment.Right,
            VerticalAlignment = VerticalAlignment.Center,
            Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"],
        };

        var entry = new GlassSliderRow { Slider = slider, Value = value, Get = get, Set = set };
        _glassRows.Add(entry);
        slider.ValueChanged += (_, e) => OnGlassSliderChanged(entry, e.NewValue);

        var holder = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 4,
            VerticalAlignment = VerticalAlignment.Center,
        };
        holder.Children.Add(slider);
        holder.Children.Add(value);
        Grid.SetColumn(holder, 1);
        row.Children.Add(holder);

        parent.Children.Add(new Border { Style = _dividerStyle });
        parent.Children.Add(row);
    }

    private void AddGlassTintRow(Panel parent)
    {
        var row = NewGlassRow("Tint", "The colour the glass is tinted with. Open to pick another.");

        var swatch = new Border
        {
            Width = 18,
            Height = 18,
            CornerRadius = new CornerRadius(4),
            BorderThickness = new Thickness(1),
            BorderBrush = new SolidColorBrush(Windows.UI.Color.FromArgb(0x40, 0x80, 0x80, 0x80)),
            VerticalAlignment = VerticalAlignment.Center,
        };
        var hex = new TextBlock
        {
            VerticalAlignment = VerticalAlignment.Center,
            Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"],
        };
        var content = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 8,
        };
        content.Children.Add(swatch);
        content.Children.Add(hex);

        var button = new Button
        {
            Content = content,
            VerticalAlignment = VerticalAlignment.Center,
            Padding = new Thickness(10, 6, 12, 6),
        };
        AutomationProperties.SetName(button, "Tint colour");

        var picker = new ColorPicker
        {
            IsAlphaEnabled = false,
            IsAlphaSliderVisible = false,
            IsAlphaTextInputVisible = false,
            IsColorChannelTextInputVisible = true,
            IsHexInputVisible = true,
            IsColorPreviewVisible = true,
            IsMoreButtonVisible = false,
            ColorSpectrumShape = ColorSpectrumShape.Box,
            MinWidth = 320,
        };
        picker.ColorChanged += OnGlassTintChanged;
        button.Flyout = new Flyout
        {
            Content = picker,
            Placement = FlyoutPlacementMode.TopEdgeAlignedRight,
        };

        _glassTintSwatch = swatch;
        _glassTintValue = hex;
        _glassTintPicker = picker;

        Grid.SetColumn(button, 1);
        row.Children.Add(button);
        parent.Children.Add(new Border { Style = _dividerStyle });
        parent.Children.Add(row);
    }

    private Grid NewGlassRow(string title, string detail)
    {
        var row = new Grid { Style = _rowStyle };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 2 };
        text.Children.Add(new TextBlock
        {
            Text = title,
            Style = (Style)Resources["GlassRowTitleStyle"],
        });
        text.Children.Add(new TextBlock
        {
            Text = detail,
            Style = (Style)Resources["GlassRowDetailStyle"],
        });
        row.Children.Add(text);
        return row;
    }

    private GlassSettings ActiveGlassSettings()
        => ActualTheme == ElementTheme.Light ? App.Settings.GlassLight : App.Settings.GlassDark;

    /// <summary>Puts the active theme's saved glass values into the Glass Lab controls.</summary>
    private void ApplyGlassLabValues()
    {
        var glass = ActiveGlassSettings();
        glass.Normalize();
        _glassLoading = true;
        foreach (var row in _glassRows)
        {
            var value = row.Get(glass);
            row.Slider.Value = value;
            row.Value.Text = FormatGlassValue(value);
        }

        if (_glassTintPicker is not null && _glassTintSwatch is not null && _glassTintValue is not null)
        {
            var color = GlassTintColor(glass);
            _glassTintPicker.Color = color;
            _glassTintSwatch.Background = new SolidColorBrush(color);
            _glassTintValue.Text = GlassTintHex(color);
        }

        _glassLoading = false;
    }

    private void OnGlassSliderChanged(GlassSliderRow row, double value)
    {
        if (_glassLoading)
        {
            row.Value.Text = FormatGlassValue(value);
            return;
        }

        if (!_loaded)
        {
            return;
        }

        var glass = ActiveGlassSettings();
        row.Set(glass, Math.Round(value, 4));
        row.Value.Text = FormatGlassValue(row.Get(glass));
        glass.Normalize();
        App.Shell?.ApplyCapsuleGlassSettings();
        ScheduleGlassSave();
    }

    private void OnGlassTintChanged(ColorPicker sender, ColorChangedEventArgs args)
    {
        if (_glassTintSwatch is not null)
        {
            _glassTintSwatch.Background = new SolidColorBrush(args.NewColor);
        }

        if (_glassTintValue is not null)
        {
            _glassTintValue.Text = GlassTintHex(args.NewColor);
        }

        if (_glassLoading || !_loaded)
        {
            return;
        }

        var glass = ActiveGlassSettings();
        glass.TintRed = args.NewColor.R / 255.0;
        glass.TintGreen = args.NewColor.G / 255.0;
        glass.TintBlue = args.NewColor.B / 255.0;
        App.Shell?.ApplyCapsuleGlassSettings();
        ScheduleGlassSave();
    }

    private void OnGlassResetClick(object sender, RoutedEventArgs e)
    {
        var light = ActualTheme == ElementTheme.Light;
        if (light)
        {
            App.Settings.GlassLight = GlassSettings.Light();
        }
        else
        {
            App.Settings.GlassDark = GlassSettings.Dark();
        }

        _glassSaveTimer?.Stop();
        _glassDirty = false;
        App.Settings.Save();
        ApplyGlassLabValues();
        App.Shell?.ApplyCapsuleGlassSettings();
        Notice($"Glass Lab is back to the {(light ? "light" : "dark")} theme's defaults.");
    }

    private void OnSettingsActualThemeChanged(FrameworkElement sender, object args)
    {
        if (!_loaded)
        {
            return;
        }

        ApplyGlassLabValues();
        App.Shell?.ApplyCapsuleGlassSettings();
    }

    private static string FormatGlassValue(double value)
        => value.ToString("0.##", CultureInfo.InvariantCulture);

    private static byte GlassChannel(double value)
        => (byte)Math.Round(Math.Clamp(value, 0, 1) * 255);

    private static Windows.UI.Color GlassTintColor(GlassSettings glass)
        => Windows.UI.Color.FromArgb(255, GlassChannel(glass.TintRed), GlassChannel(glass.TintGreen), GlassChannel(glass.TintBlue));

    private static string GlassTintHex(Windows.UI.Color color)
        => $"#{color.R:X2}{color.G:X2}{color.B:X2}";

    private void ScheduleGlassSave()
    {
        if (_glassSaveTimer is null)
        {
            _glassSaveTimer = DispatcherQueue.CreateTimer();
            _glassSaveTimer.Interval = TimeSpan.FromMilliseconds(350);
            _glassSaveTimer.IsRepeating = false;
            _glassSaveTimer.Tick += (_, _) =>
            {
                _glassSaveTimer.Stop();
                _glassDirty = false;
                App.Settings.Save();
            };
        }

        _glassDirty = true;
        _glassSaveTimer.Stop();
        _glassSaveTimer.Start();
    }

    private void FlushGlassSave()
    {
        if (!_glassDirty)
        {
            return;
        }

        _glassDirty = false;
        _glassSaveTimer?.Stop();
        App.Settings.Save();
    }

    // MARK: privacy

    private void OnKeepHistoryToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.SavesListeningHistory = KeepHistorySwitch.IsOn);
    }

    private void OnKeepSearchHistoryToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded) return;
        App.Settings.Update(s => s.SavesSearchHistory = KeepSearchHistorySwitch.IsOn);
    }

    private void OnOpenHistoryClick(object sender, RoutedEventArgs e) => Navigator.Go(typeof(HistoryPage));

    private void OnOpenStatsClick(object sender, RoutedEventArgs e) => Navigator.Go(typeof(StatsPage));

    private void OnClearHistoryClick(object sender, RoutedEventArgs e)
    {
        App.Library.ClearHistory();
        Notice("The listening history is empty.");
    }

    private void OnClearSearchesClick(object sender, RoutedEventArgs e)
    {
        App.Library.ClearSearches();
        Notice("The search history is empty.");
    }

    private void OnClearStatsClick(object sender, RoutedEventArgs e)
    {
        App.Library.ClearStats();
        Notice("The listening stats are empty.");
    }

    // MARK: storage

    private void OnCacheLimitChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!_loaded || CacheLimitBox.SelectedIndex < 0) return;
        var limit = Enum.GetValues<CacheLimit>()[CacheLimitBox.SelectedIndex];
        App.Settings.Update(s => s.CacheLimit = limit);
        App.AudioStore.CacheLimit = (long)limit;
        RefreshStorage();
    }

    private void OnClearCacheClick(object sender, RoutedEventArgs e)
    {
        App.AudioStore.ClearCache();
        RefreshStorage();
        Notice("The listening cache is empty.");
    }

    /// <summary>What is kept on disk, said plainly.</summary>
    private void RefreshStorage()
    {
        var limit = (long)App.Settings.CacheLimit;
        CacheSizeText.Text = $"{Size(App.AudioStore.CacheBytes)} of {Size(limit)} used.";
        ApplySettingsSearch();
    }

    // MARK: suggest less

    /// <summary>The songs and artists kept out of what FluentMusic suggests, each with a way back.</summary>
    private void RefreshSuggestLess()
    {
        var hidden = App.Library.NotInterested;
        SuggestLessNote.Text = hidden.IsEmpty
            ? "Choose Suggest less on a song to keep it, or its artist, out of Home, mixes, radio and autoplay."
            : "Kept out of Home, mixes, radio and autoplay. Songs you pick yourself still play.";
        SuggestLessList.Children.Clear();
        foreach (var artist in hidden.Artists)
        {
            AddSuggestLessRow(artist.Name, "Artist", () => App.Library.Unhide(artist));
        }

        foreach (var song in hidden.Songs)
        {
            AddSuggestLessRow(song.Title, song.ArtistLine, () => App.Library.Unhide(song));
        }

        ApplySettingsSearch();
    }

    private void AddSuggestLessRow(string title, string detail, Action again)
    {
        SuggestLessList.Children.Add(new Border { Style = (Style)Resources["SettingsDivider"] });
        var row = new Grid { Style = (Style)Resources["SettingsRow"] };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 2 };
        text.Children.Add(new TextBlock
        {
            Text = title,
            Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"],
            TextTrimming = TextTrimming.CharacterEllipsis,
        });
        text.Children.Add(new TextBlock
        {
            Text = detail,
            Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
            Foreground = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
            TextTrimming = TextTrimming.CharacterEllipsis,
        });
        row.Children.Add(text);
        var button = new Button { Content = "Suggest again", VerticalAlignment = VerticalAlignment.Center };
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(button, $"Suggest {title} again");
        button.Click += (_, _) => again();
        Grid.SetColumn(button, 1);
        row.Children.Add(button);
        SuggestLessList.Children.Add(row);
    }

    // MARK: youtube music

    /// <summary>Who is signed in, what the account is doing, and the one action that fits:
    /// sign in, sync, or sign in again after YouTube ended the session.</summary>
    private void RefreshYouTube()
    {
        var account = App.Account;
        var signedIn = account.IsSignedIn;
        var expired = account.IsExpired;

        YouTubeLibrarySwitch.IsEnabled = signedIn;
        YouTubePlaysSwitch.IsEnabled = signedIn;
        YouTubeSignOutButton.Visibility = signedIn ? Visibility.Visible : Visibility.Collapsed;
        YouTubeButton.Visibility = !signedIn || expired ? Visibility.Visible : Visibility.Collapsed;
        YouTubeButton.Content = signedIn ? "Sign in again…" : "Sign in…";
        YouTubeSyncButton.Visibility = signedIn && !expired && App.Settings.SyncsYouTubeLibrary
            ? Visibility.Visible
            : Visibility.Collapsed;
        YouTubeSyncButton.IsEnabled = !account.IsSyncing;

        if (!signedIn)
        {
            YouTubeTitle.Text = "Not signed in";
            YouTubeText.Text = "Sign in to bring your likes, saved albums, playlists and artists to FluentMusic. Everything already here stays.";
            ApplySettingsSearch();
            return;
        }

        YouTubeTitle.Text = account.Info?.Handle ?? account.Info?.Name ?? "Signed in";
        YouTubeText.Text = expired
            ? "YouTube signed this session out. Sign in again to keep the library in step."
            : account.IsSyncing
                ? "Bringing in your library…"
                : !App.Settings.SyncsYouTubeLibrary
                    ? "Signed in. Library sync is off, so likes and saves stay on this PC."
                    : "Signed in. Your likes, saved albums, playlists and artists stay in step with YouTube Music.";
        ApplySettingsSearch();
    }

    private void OnProfilesClick(object sender, RoutedEventArgs e) => _ = ProfilesDialog.ShowAsync();

    private async void OnYouTubeClick(object sender, RoutedEventArgs e)
    {
        await YouTubeSignInDialog.ShowSignInAsync();
    }

    private async void OnYouTubeSyncClick(object sender, RoutedEventArgs e)
    {
        await App.Account.SyncAsync(force: true);
        RefreshYouTube();
    }

    private async void OnYouTubeSignOutClick(object sender, RoutedEventArgs e)
    {
        if (await Dialogs.ConfirmAsync(
                "Sign out of YouTube Music?",
                "The library stays on this PC with its likes, playlists and history. Your YouTube Music account isn't affected.",
                "Sign Out"))
        {
            App.Account.SignOut();
            Notice("Signed out of YouTube Music. The library is still here.");
        }
    }

    private void OnYouTubeLibraryToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded || YouTubeLibrarySwitch.IsOn == App.Settings.SyncsYouTubeLibrary) return;
        App.Settings.Update(s => s.SyncsYouTubeLibrary = YouTubeLibrarySwitch.IsOn);
        RefreshYouTube();
    }

    private void OnYouTubePlaysToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded || YouTubePlaysSwitch.IsOn == App.Settings.SendsPlaysToYouTube) return;
        App.Settings.Update(s => s.SendsPlaysToYouTube = YouTubePlaysSwitch.IsOn);
    }

    // MARK: last.fm

    private void RefreshLastFm()
    {
        var lastFm = App.LastFm;
        LastFmTitle.Text = lastFm.IsConnected
            ? lastFm.IsEnabled ? $"Connected as {lastFm.User}" : $"Connected as {lastFm.User}, scrobbling off"
            : "Not connected";
        LastFmButton.Content = lastFm.IsConnected ? "Open" : "Connect…";
        ApplySettingsSearch();
    }

    private void OnLastFmClick(object sender, RoutedEventArgs e) => Navigator.Go(typeof(LastFmPage));

    // MARK: discord

    /// <summary>The switch, and a line that says what Discord is doing with it.</summary>
    private void RefreshDiscord()
    {
        var settings = App.Settings;
        DiscordSwitch.IsOn = settings.SharesOnDiscord;
        DiscordText.Text = !settings.SharesOnDiscord
            ? "Your Discord profile shows \u201cListening to\u201d the song, with its cover and a link to it on YouTube Music. It needs the Discord app open on this PC."
            : !settings.SavesListeningHistory
                ? "Paused while listening history is off."
                : App.Discord.Status switch
                {
                    FluentMusic.Core.Discord.DiscordPresence.Phase.Showing => "Showing on your profile.",
                    FluentMusic.Core.Discord.DiscordPresence.Phase.Unavailable => "Discord isn\u2019t open. The song shows as soon as it is.",
                    FluentMusic.Core.Discord.DiscordPresence.Phase.Refused => "Discord didn\u2019t accept this song\u2019s card.",
                    _ => "Shows the next song you play.",
                };
        ApplySettingsSearch();
    }

    private void OnDiscordToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded || DiscordSwitch.IsOn == App.Settings.SharesOnDiscord) return;
        App.Settings.Update(s => s.SharesOnDiscord = DiscordSwitch.IsOn);
        RefreshDiscord();
    }

    // MARK: downloads

    private void RefreshDownloads()
    {
        var count = App.Downloads.Songs.Length;
        DownloadsText.Text = count == 0
            ? "Downloaded songs play without a connection and stay until you remove them."
            : $"{Format.Songs(count)} · {Format.Bytes(App.Downloads.Bytes)}. They play without a connection and stay until you remove them.";
        RemoveDownloadsButton.IsEnabled = count > 0;
        ApplySettingsSearch();
    }

    private void OnShowDownloadsClick(object sender, RoutedEventArgs e) => Navigator.Go(typeof(SongsPage), "downloads");

    private async void OnRemoveDownloadsClick(object sender, RoutedEventArgs e)
    {
        if (await Dialogs.ConfirmAsync("Remove all downloads?",
                "They'll play from YouTube again, which needs a connection.", "Remove All"))
        {
            App.Downloads.RemoveAll();
        }
    }

    // MARK: backup

    private void OnAndroidImportClick(object sender, RoutedEventArgs e) => _ = AndroidImport.RunAsync();

    private async void OnExportLibraryClick(object sender, RoutedEventArgs e)
    {
        if (App.Shell is not { } shell)
        {
            return;
        }

        var picker = new FileSavePicker
        {
            SuggestedFileName = $"fluentmusic-library-{DateTime.Now:yyyy-MM-dd}",
        };
        WinRT.Interop.InitializeWithWindow.Initialize(
            picker, WinRT.Interop.WindowNative.GetWindowHandle(shell));
        picker.FileTypeChoices.Add("FluentMusic library backup", new List<string> { ".json" });

        var file = await picker.PickSaveFileAsync();
        if (file is null)
        {
            return;
        }

        try
        {
            await File.WriteAllBytesAsync(file.Path, App.Library.BackupData());
            Notice("The library was exported.");
        }
        catch (Exception error)
        {
            Notice($"The library couldn't be written: {error.Message}");
        }
    }

    private async void OnRestoreLibraryClick(object sender, RoutedEventArgs e)
    {
        if (App.Shell is not { } shell)
        {
            return;
        }

        var picker = new FileOpenPicker();
        WinRT.Interop.InitializeWithWindow.Initialize(
            picker, WinRT.Interop.WindowNative.GetWindowHandle(shell));
        picker.FileTypeFilter.Add(".json");
        picker.FileTypeFilter.Add("*");

        var file = await picker.PickSingleFileAsync();
        if (file is null)
        {
            return;
        }

        var confirm = new ContentDialog
        {
            Title = "Restore this backup?",
            Content = "Likes, playlists, saved albums, history, stats and lyrics offsets here are replaced with the file's. This cannot be undone.",
            PrimaryButtonText = "Restore",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
            XamlRoot = XamlRoot,
        };
        if (await confirm.ShowAsync() != ContentDialogResult.Primary)
        {
            return;
        }

        try
        {
            App.Library.Restore(await File.ReadAllBytesAsync(file.Path));
            Notice("The library was restored from the backup.");
        }
        catch (LibraryBackupException)
        {
            Notice("That file isn't a FluentMusic library backup.");
        }
        catch (Exception error)
        {
            Notice($"The backup couldn't be read: {error.Message}");
        }
    }

    private void OnOpenDataFolderClick(object sender, RoutedEventArgs e)
    {
        try
        {
            Process.Start(new ProcessStartInfo
            {
                FileName = "explorer.exe",
                Arguments = $"\"{App.DataDirectory}\"",
                UseShellExecute = true,
            });
        }
        catch (Exception)
        {
            Notice($"FluentMusic's data is in {App.DataDirectory}.");
        }
    }

    // MARK: about

    private void OnRepositoryClick(object sender, RoutedEventArgs e)
    {
        try
        {
            Process.Start(new ProcessStartInfo("https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter") { UseShellExecute = true });
        }
        catch (Exception)
        {
            // A machine without a browser still has the page in the README.
        }
    }

    // MARK: updates

    /// <summary>Draws the updater's current state into the About card. The service raises
    /// Changed from a pool thread, so every caller is already on the UI thread.</summary>
    private void RefreshUpdates()
    {
        if (UpdateStatusText is null)
        {
            return;
        }

        var updates = App.Updates;
        _syncingUpdates = true;
        AutoUpdateSwitch.IsOn = App.Settings.ChecksForUpdates;
        _syncingUpdates = false;

        var status = updates.Status;
        if (!App.Settings.ChecksForUpdates && updates.State is UpdateState.Idle or UpdateState.UpToDate)
        {
            status = "Automatic checks are off.";
        }
        else if (updates.State == UpdateState.UpToDate && updates.LastChecked is { } checkedAt)
        {
            status = $"{status} · checked {checkedAt:HH:mm}";
        }

        UpdateStatusText.Text = status;
        ToolTipService.SetToolTip(UpdateStatusText, updates.Error);
        CheckUpdatesButton.IsEnabled = updates.State is not
            (UpdateState.Checking or UpdateState.Downloading or UpdateState.Installing);

        var has = updates.Latest is not null && updates.HasUpdate;
        UpdateAvailablePanel.Visibility = has ? Visibility.Visible : Visibility.Collapsed;
        if (!has)
        {
            return;
        }

        var release = updates.Latest!;
        UpdateVersionText.Text = updates.State switch
        {
            UpdateState.Ready => $"FluentMusic {release.Version} is ready to install",
            UpdateState.Installing => $"Installing FluentMusic {release.Version}…",
            _ => $"FluentMusic {release.Version} is available",
        };
        UpdatePublishedText.Text = release.PublishedAt > DateTimeOffset.MinValue
            ? $"Released {release.PublishedAt.LocalDateTime:d MMM yyyy}"
            : "";

        var notes = release.Notes.Trim();
        UpdateNotesText.Text = notes.Length > 900 ? notes[..900].TrimEnd() + "…" : notes;
        UpdateNotesText.Visibility = notes.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        UpdateErrorText.Text = updates.Error ?? "";
        UpdateErrorText.Visibility = string.IsNullOrWhiteSpace(updates.Error)
            ? Visibility.Collapsed
            : Visibility.Visible;

        switch (updates.State)
        {
            case UpdateState.Downloading:
                UpdateActionButton.Content = $"Downloading {updates.Progress:P0}";
                UpdateActionButton.IsEnabled = false;
                UpdateProgressBar.Visibility = Visibility.Visible;
                UpdateProgressBar.Value = Math.Clamp(updates.Progress * 100, 0, 100);
                break;
            case UpdateState.Ready:
                UpdateActionButton.Content = "Install and restart";
                UpdateActionButton.IsEnabled = true;
                UpdateProgressBar.Visibility = Visibility.Visible;
                UpdateProgressBar.Value = 100;
                break;
            case UpdateState.Installing:
                UpdateActionButton.Content = "Installing…";
                UpdateActionButton.IsEnabled = false;
                break;
            default:
                UpdateActionButton.Content = updates.State == UpdateState.Failed
                    ? "Try again"
                    : "Download update";
                UpdateActionButton.IsEnabled = true;
                UpdateProgressBar.Visibility = Visibility.Collapsed;
                break;
        }
    }

    private void OnAutoUpdateToggled(object sender, RoutedEventArgs e)
    {
        if (!_loaded || _syncingUpdates)
        {
            return;
        }

        var on = AutoUpdateSwitch.IsOn;
        App.Settings.Update(settings => settings.ChecksForUpdates = on);
        if (on)
        {
            _ = App.Updates.CheckAsync(manual: false);
        }
        else
        {
            RefreshUpdates();
        }
    }

    private async void OnCheckUpdatesClick(object sender, RoutedEventArgs e)
    {
        if (!_loaded)
        {
            return;
        }

        CheckUpdatesButton.IsEnabled = false;
        try
        {
            await App.Updates.CheckAsync(manual: true);
        }
        catch (Exception error)
        {
            Notice($"Couldn't check for updates: {error.Message}");
        }

        if (_loaded)
        {
            RefreshUpdates();
        }
    }

    private async void OnUpdateActionClick(object sender, RoutedEventArgs e)
    {
        var updates = App.Updates;
        if (updates.State == UpdateState.Ready)
        {
            await ConfirmInstallUpdateAsync();
            return;
        }

        if (updates.State is not (UpdateState.Available or UpdateState.Failed))
        {
            return;
        }

        try
        {
            if (await updates.DownloadAsync())
            {
                await ConfirmInstallUpdateAsync();
            }
        }
        catch (Exception error)
        {
            Notice($"The update couldn't be downloaded: {error.Message}");
        }

        if (_loaded)
        {
            RefreshUpdates();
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
            XamlRoot = XamlRoot,
            Title = "Install and restart?",
            Content = $"FluentMusic {release.Version} will replace this copy of FluentMusic and reopen in a moment.",
            PrimaryButtonText = "Install and restart",
            CloseButtonText = "Later",
            DefaultButton = ContentDialogButton.Primary,
        };
        if (await dialog.ShowAsync() == ContentDialogResult.Primary && _loaded)
        {
            App.Updates.InstallAndRestart();
            RefreshUpdates();
        }
    }

    private void OnUpdateNotesClick(object sender, RoutedEventArgs e) => App.Updates.OpenReleasePage();

    /// <summary>A short note that something happened, the way the shell says it.</summary>
    private void Notice(string message)
    {
        NoticeBar.Message = message;
        NoticeBar.IsOpen = true;
    }
}
