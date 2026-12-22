using System;
using FluentMusic.Core;
using FluentMusic.Core.Video;

namespace FluentMusic.Playback;

/// <summary>
/// The link between the song in the music player and the music video playing over it.
/// Now Playing, the player bar and the floating card all read the same session, so they
/// agree on what is heard and drawn: the video owns the transport, the scrubber, the
/// position and the lyrics while its song is current, and once a video belongs to
/// another song (or the player no longer holds it) the session is gone and the music
/// player takes over again. External videos opened from the Videos tab never enter a
/// session.
/// </summary>
public static class VideoSession
{
    private static VideoPlaybackService Video => VideoPlaybackService.Instance;

    /// <summary>The song this video was started for.</summary>
    public static string? SongId { get; private set; }

    /// <summary>The video started for that song.</summary>
    public static string? VideoId { get; private set; }

    /// <summary>The video, only while the one player still holds that exact video.</summary>
    public static Video? Current =>
        VideoId is not null && Video.Current?.Id == VideoId ? Video.Current : null;

    /// <summary>Whether this song is the one whose video is playing in the session.</summary>
    public static bool IsCurrentSong(Song? song) =>
        song is not null
        && SongId == song.Id
        && VideoId is not null
        && Video.Current?.Id == VideoId;

    /// <summary>Starts the video for this song as the active session.</summary>
    public static void Play(Song song, Video video)
    {
        SongId = song.Id;
        VideoId = video.Id;
        _ = Video.PlayAsync(video);
    }

    /// <summary>Drops the session and stops its video, optionally bringing the song back.</summary>
    public static void Stop(bool resumeMusic = true)
    {
        if (SongId is null && VideoId is null)
        {
            return;
        }

        SongId = null;
        VideoId = null;
        Video.Stop(resumeMusic);
    }

    /// <summary>Forgets a session whose video the player no longer has.</summary>
    public static void Prune()
    {
        if (VideoId is not null && Video.Current?.Id != VideoId)
        {
            SongId = null;
            VideoId = null;
        }
    }
}
