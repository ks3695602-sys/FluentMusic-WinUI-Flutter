using System;
using Microsoft.UI.Xaml.Controls;

namespace FluentMusic.Pages;

/// <summary>
/// The tabs along the top of the Videos pages. Every destination is reached from the
/// Videos page itself; the sidebar keeps just the one Videos item, lit for all of them.
/// </summary>
internal static class VideoTabs
{
    public const string Home = "home";
    public const string Subscriptions = "subscriptions";
    public const string Explore = "explore";
    public const string Channels = "channels";
    public const string WatchLater = "later";
    public const string Liked = "liked";
    public const string History = "history";

    /// <summary>The tab a list kind belongs to; empty for search, which has no tab.</summary>
    public static string TagFor(VideoListKind kind) => kind switch
    {
        VideoListKind.Subscriptions => Subscriptions,
        VideoListKind.Channels => Channels,
        VideoListKind.WatchLater => WatchLater,
        VideoListKind.Liked => Liked,
        VideoListKind.History => History,
        VideoListKind.Search => "",
        _ => Home,
    };

    /// <summary>Lights the tab matching the open destination without opening it again.</summary>
    public static void Select(SelectorBar bar, string tag)
    {
        foreach (var entry in bar.Items)
        {
            if ((entry.Tag as string) != tag)
            {
                continue;
            }

            if (bar.SelectedItem != entry)
            {
                bar.SelectedItem = entry;
            }

            return;
        }
    }

    /// <summary>Opens a destination as its own Videos section: a tab switch drops what
    /// was behind it, the same way the sidebar's sections do.</summary>
    public static void Open(string tag)
    {
        switch (tag)
        {
            case Explore:
                App.Shell?.NavigateRoot(typeof(VideoExplorePage), null, "video-explore");
                break;
            case Subscriptions:
                App.Shell?.NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.Subscriptions), "video-subscriptions");
                break;
            case Channels:
                App.Shell?.NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.Channels), "video-channels");
                break;
            case WatchLater:
                App.Shell?.NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.WatchLater), "video-later");
                break;
            case Liked:
                App.Shell?.NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.Liked), "video-liked");
                break;
            case History:
                App.Shell?.NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.History), "video-history");
                break;
            case Home:
                App.Shell?.NavigateRoot(typeof(VideoListPage), new VideoListRequest(VideoListKind.Home), "video-home");
                break;
        }
    }
}
