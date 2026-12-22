using System;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using FluentMusic.Core;
using FluentMusic.Core.Video;
using FluentMusic.Services;

namespace FluentMusic.Helpers;

/// <summary>
/// "Convert to Video": finds the official music video of a song, the way FluentMusic for
/// Android does. The candidates are YouTube's video search for "title artist official music
/// video", scored on the title, the artist (in the title or the channel), the duration and
/// official-channel words; live, cover, remix, lyric and instrumental uploads are pushed down.
/// A score is only accepted when it is clearly better than a random result.
/// </summary>
public static class VideoConvert
{
    /// <summary>The score a candidate must beat to count as the song's video.</summary>
    private const int MinimumScore = 35;

    public static async Task<Video?> FindAsync(Song song, CancellationToken cancel = default)
    {
        // A song that already is a video needs no search: it is its own picture.
        if (song.IsVideo)
        {
            return new Video(
                song.Id,
                song.Title,
                new ChannelRef(null, song.ArtistLine),
                song.Artwork,
                song.Duration);
        }

        try
        {
            var query = $"{song.Title} {song.ArtistLine} official music video";
            var results = await EngineHost.Music.SearchVideosAsync(query, cancel);

            Video? best = null;
            var bestScore = MinimumScore;
            foreach (var video in results.Videos.Videos.Take(24))
            {
                // The audio's own upload is the track, not a separate picture.
                if (video.Id == song.Id || video.IsLive)
                {
                    continue;
                }

                var score = Score(video, song);
                if (score > bestScore)
                {
                    best = video;
                    bestScore = score;
                }
            }

            return best;
        }
        catch (OperationCanceledException)
        {
            return null;
        }
        catch (Exception)
        {
            return null;
        }
    }

    private static int Score(Video video, Song song)
    {
        var title = song.Title.ToLowerInvariant();
        var artist = song.ArtistLine.ToLowerInvariant();
        var videoTitle = video.Title.ToLowerInvariant();
        var channel = (video.Channel?.Name ?? "").ToLowerInvariant();

        var score = 0;

        // Title match: the whole title, or a word from it.
        if (videoTitle.Contains(title, StringComparison.Ordinal))
        {
            score += 30;
        }
        else if (Words(title).Any(word => videoTitle.Contains(word, StringComparison.Ordinal)))
        {
            score += 15;
        }

        // Artist match: in the clip's title or in the channel's name.
        if (videoTitle.Contains(artist, StringComparison.Ordinal) ||
            channel.Contains(artist, StringComparison.Ordinal))
        {
            score += 25;
        }
        else if (Words(artist).Any(word =>
            videoTitle.Contains(word, StringComparison.Ordinal) ||
            channel.Contains(word, StringComparison.Ordinal)))
        {
            score += 10;
        }

        // The official upload is usually the same length as the track.
        if (song.Duration is { } duration && video.Duration is { } videoDuration)
        {
            var difference = Math.Abs(videoDuration - duration);
            score += difference <= 5 ? 20
                : difference <= 10 ? 10
                : difference <= 30 ? 5
                : 0;
        }

        if (channel.Contains("official", StringComparison.Ordinal) ||
            channel.Contains("vevo", StringComparison.Ordinal) ||
            channel.Contains("music", StringComparison.Ordinal) ||
            videoTitle.Contains("official", StringComparison.Ordinal) ||
            videoTitle.Contains("music video", StringComparison.Ordinal))
        {
            score += 15;
        }

        // Not the official clip: someone else's live take, cover, remix or lyric video.
        if (videoTitle.Contains("live", StringComparison.Ordinal) ||
            videoTitle.Contains("cover", StringComparison.Ordinal) ||
            videoTitle.Contains("remix", StringComparison.Ordinal) ||
            videoTitle.Contains("lyric", StringComparison.Ordinal) ||
            videoTitle.Contains("audio", StringComparison.Ordinal) ||
            videoTitle.Contains("instrumental", StringComparison.Ordinal))
        {
            score -= 15;
        }

        return score;
    }

    private static string[] Words(string text) =>
        text.Split([' ', ',', '&', '(', ')', '-', '/', '|'], StringSplitOptions.RemoveEmptyEntries)
            .Where(word => word.Length > 2)
            .ToArray();
}