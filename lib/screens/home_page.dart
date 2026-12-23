/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/mornye_player/routes/now_playing_route.dart';
import 'package:musify/mornye_player/screens/mornye_player_screen.dart';
import 'package:musify/services/account_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/search_bridge.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/ytmusic_library_store.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/async_loader.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/utilities/listening_stats_utils.dart';
import 'package:musify/widgets/announcement_box.dart';
import 'package:musify/widgets/chrome/fluent_page_header.dart';
import 'package:musify/widgets/explore/explore_mood_sheet.dart';
import 'package:musify/widgets/home/home_artists_rail.dart';
import 'package:musify/widgets/home/home_genres.dart';
import 'package:musify/widgets/home/home_hero.dart';
import 'package:musify/widgets/home/home_moods_section.dart';
import 'package:musify/widgets/home/home_quick_picks.dart';
import 'package:musify/widgets/home/home_ytmusic_shelves.dart';
import 'package:musify/widgets/listening_recap_card.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/playlist_artwork.dart';
import 'package:musify/widgets/playlist_cube.dart';
import 'package:musify/widgets/recommended_songs_section.dart';
import 'package:musify/widgets/section_header.dart';
import 'package:musify/widgets/song_glass_menu.dart';
import 'package:musify/widgets/top_picks/featured_cards.dart';
import 'package:musify/widgets/top_picks/top_picks_section.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final Future<List> _suggestedPlaylistsFuture;
  Future<List>? _musicVideosFuture;
  late Future<List> _recommendedSongsFuture;

  @override
  void initState() {
    super.initState();
    _suggestedPlaylistsFuture = getPlaylists(
      playlistsNum: recommendedCubesNumber,
    );
    _recommendedSongsFuture = getRecommendedSongs();
    _loadHomeMusicVideos();
    musicVideoEnabled.addListener(_onMusicVideoSettingChanged);
    externalRecommendations.addListener(_refreshRecommendedSongs);
    // Restore the cached account library immediately, then refresh it in the
    // background if the last sync is older than six hours.
    unawaited(restoreYtMusicLibrary().then((_) => autoSyncYtMusicLibrary()));
  }

  @override
  void dispose() {
    musicVideoEnabled.removeListener(_onMusicVideoSettingChanged);
    externalRecommendations.removeListener(_refreshRecommendedSongs);
    super.dispose();
  }

  String _homeMusicVideoQuery() {
    final seedArtist = userRecentlyPlayed.value
        .whereType<Map>()
        .map((song) => song['artist']?.toString().trim() ?? '')
        .firstWhere((artist) => artist.isNotEmpty, orElse: () => '');
    return seedArtist.isEmpty ? 'music videos' : '$seedArtist music videos';
  }

  /// Fetches the video rail only while the listener has music videos on, so a
  /// disabled setting costs no network request or quota.
  void _loadHomeMusicVideos() {
    if (!musicVideoEnabled.value) {
      _musicVideosFuture = null;
      return;
    }
    _musicVideosFuture ??= fetchMusicVideos(_homeMusicVideoQuery());
  }

  void _onMusicVideoSettingChanged() {
    if (!mounted) return;
    setState(_loadHomeMusicVideos);
  }

  void _refreshRecommendedSongs() {
    if (!mounted) return;
    setState(() {
      _recommendedSongsFuture = getRecommendedSongs();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF000000) : const Color(0xFFF7F7FA);
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final screenSize = MediaQuery.sizeOf(context);
    final shortLandscape =
        screenSize.height < screenSize.width && screenSize.height < 720;
    final profileName = accountService.displayName.trim();
    final profileInitial = profileName.isEmpty || profileName == 'Guest'
        ? ''
        : profileName.characters.first.toUpperCase();

    return Scaffold(
      backgroundColor: surface,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          // iOS-style rubber banding: the same spring feel as Apple Music.
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: <Widget>[
            SliverPersistentHeader(
              pinned: true,
              delegate: FluentPageHeaderDelegate(
                title: context.l10n?.home ?? 'Home',
                isDark: isDark,
                expandedExtent: shortLandscape ? 78.0 : 104.0,
                expandedTitleSize: shortLandscape ? 30.0 : 34.0,
                horizontalInset: screenSize.width >= 700 ? 24 : 16,
                actions: [
                  FluentHeaderAction(
                    icon: Icon(
                      CupertinoIcons.search,
                      color: titleColor,
                      size: 21,
                    ),
                    onPressed: InlineSearchBridge.requestActivate,
                    semanticLabel: 'Search',
                  ),
                  FluentHeaderAction(
                    icon: profileInitial.isEmpty
                        ? Icon(
                            CupertinoIcons.person_crop_circle_fill,
                            color: titleColor,
                            size: 23,
                          )
                        : Text(
                            profileInitial,
                            style: TextStyle(
                              color: titleColor,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                    onPressed: () => context.go(NavigationManager.settingsPath),
                    semanticLabel: 'Open profile',
                  ),
                ],
              ),
            ),
            // Announcement (only when a remote message exists)
            SliverToBoxAdapter(
              child: ValueListenableBuilder<String?>(
                valueListenable: announcementURL,
                builder: (_, _url, __) {
                  if (_url == null) return const SizedBox.shrink();
                  final isSponsorshipAnnouncement =
                      isSponsorshipAnnouncementUrl(_url);
                  final _message = isSponsorshipAnnouncement
                      ? context.l10n!.sponsorProject
                      : context.l10n!.newAnnouncement;
                  final _icon = isSponsorshipAnnouncement
                      ? FluentIcons.heart_24_filled
                      : FluentIcons.megaphone_24_filled;

                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: AnnouncementBox(
                      message: _message,
                      url: _url,
                      icon: _icon,
                      onDismiss: () async {
                        announcementURL.value = null;
                      },
                    ),
                  );
                },
              ),
            ),
            // Every Home shelf is permanent; there is no More/Less toggle.
            SliverToBoxAdapter(child: _buildQuickPicksSection()),
            SliverToBoxAdapter(child: _buildRecentlyPlayedSection()),
            SliverToBoxAdapter(child: _buildMoodsSection()),
            SliverToBoxAdapter(child: _buildMusicVideosSection()),
            const SliverToBoxAdapter(child: HomeHero()),
            const SliverToBoxAdapter(child: HomeYtMusicShelves()),
            SliverToBoxAdapter(child: _buildSuggestedPlaylists()),
            SliverToBoxAdapter(
              child: _buildSuggestedPlaylists(showOnlyLiked: true),
            ),
            SliverToBoxAdapter(child: _buildRecommendedSongsSection()),
            SliverToBoxAdapter(child: _buildArtistsSection()),
            SliverToBoxAdapter(child: _buildCurrentMonthRecapSection()),
            SliverToBoxAdapter(child: _buildGenresSection()),
            // Keeps the last row comfortably above the glass dock.
            const SliverMiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentlyPlayedSection() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final itemTitleColor = isDark
        ? CupertinoColors.white
        : const Color(0xFF1C1C1E);
    final itemSubColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.65)
        : const Color(0xFF8E8E93);
    final inset = _homeInset(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final wide = screenWidth >= 700;
    final coverSize = wide ? 160.0 : (screenWidth * 0.32).clamp(120.0, 150.0);
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    return ValueListenableBuilder<List>(
      valueListenable: userRecentlyPlayed,
      builder: (context, recents, _) {
        if (recents.isEmpty) return const SizedBox.shrink();
        final displaySongs = recents.take(16).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HomeSectionHeading(
              title: context.l10n?.recentlyPlayed ?? 'Recently Played',
              inset: inset,
            ),
            SizedBox(
              height: coverSize + 54 * textScale,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(inset, 2, inset, 0),
                clipBehavior: Clip.none,
                itemCount: displaySongs.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (context, index) => SizedBox(
                  width: coverSize,
                  child: _recentCoverCard(
                    displaySongs[index],
                    index,
                    recents,
                    coverSize,
                    itemTitleColor,
                    itemSubColor,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSuggestedPlaylists({bool showOnlyLiked = false}) {
    if (showOnlyLiked) {
      return ValueListenableBuilder<List<Map>>(
        valueListenable: userLikedPlaylists,
        builder: (_, likedPlaylists, __) => _buildSuggestedPlaylistsSection(
          likedPlaylists
              .where((playlist) => !isArtistPlaylist(playlist))
              .take(recommendedCubesNumber)
              .toList(),
          showOnlyLiked: true,
        ),
      );
    }

    return AsyncLoader<List<dynamic>>(
      future: _suggestedPlaylistsFuture,
      builder: (context, playlists) =>
          _buildSuggestedPlaylistsSection(playlists),
    );
  }

  Widget _buildSuggestedPlaylistsSection(
    List<dynamic> playlists, {
    bool showOnlyLiked = false,
  }) {
    if (playlists.isEmpty) return const SizedBox.shrink();

    final sectionTitle = showOnlyLiked
        ? context.l10n!.backToFavorites
        : context.l10n!.suggestedPlaylists;
    final itemsNumber = playlists.length.clamp(0, recommendedCubesNumber);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final itemTitleColor = isDark
        ? CupertinoColors.white
        : const Color(0xFF1C1C1E);
    final itemSubColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.65)
        : const Color(0xFF8E8E93);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(title: sectionTitle),
        ),
        SizedBox(
          height: 236,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            clipBehavior: Clip.none,
            itemCount: itemsNumber,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final playlist = playlists[index];
              final title = playlist['title']?.toString() ?? '';
              final subtitle =
                  playlist['author']?.toString() ??
                  (playlist['isAlbum'] == true
                      ? (context.l10n?.album ?? 'Album')
                      : (context.l10n?.playlist ?? 'Playlist'));

              return SizedBox(
                width: 168,
                child: GestureDetector(
                  onTap: () =>
                      context.push('/home/playlist/${playlist['ytid']}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PlaylistCube(
                        playlist,
                        size: 168,
                        borderRadius: 20,
                        showTypeLabel: false,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: itemTitleColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: itemSubColor, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  static const int _quickPickCount = 12;

  /// Editorial first shelf: WinUI mixes and stations interleaved with songs
  /// picked for this listener, so the row never reads like a plain grid of
  /// album covers. Editorial cards still show on a cold start with no picks.
  Widget _buildQuickPicksSection() {
    return AsyncLoader<List<dynamic>>(
      future: _recommendedSongsFuture,
      builder: (context, data) {
        final picks = data.take(_quickPickCount).toList(growable: false);
        return TopPicksSection(
          songs: picks,
          inset: _homeInset(context),
          onPlay: (index) => _playQuickPick(picks, index),
          onFeaturedTap: _openFeaturedCard,
        );
      },
    );
  }

  /// Home's “Find Your Mood” shelf using the real WinUI mood artwork.
  Widget _buildMoodsSection() {
    return HomeMoodsSection(
      inset: _homeInset(context),
      onMoodTap: _openMoodCard,
    );
  }

  static ExploreMood _exploreMoodFor(
    String label,
    String query,
    String subtitle,
    String imageAsset,
    String paletteMood,
  ) {
    final palette = exploreMoods.firstWhere(
      (candidate) => candidate.label == paletteMood,
      orElse: () => exploreMoods.first,
    );
    return ExploreMood(
      label: label,
      query: query,
      subtitle: subtitle,
      icon: palette.icon,
      colors: palette.colors,
      imageAsset: imageAsset,
    );
  }

  void _openFeaturedCard(FeaturedCard card) {
    final paletteMood = switch (card.action) {
      FeaturedAction.recap => 'On Repeat',
      FeaturedAction.newMusic => 'Feel Good',
      FeaturedAction.heavyRotation => 'On Repeat',
      FeaturedAction.discovery => 'Focus',
      FeaturedAction.energyMix => 'Energy',
      FeaturedAction.personalStation => 'On Repeat',
      FeaturedAction.artistStation => 'Feel Good',
    };
    showExploreMoodSheet(
      context,
      _exploreMoodFor(
        card.title,
        card.query,
        card.subtitle,
        card.asset,
        paletteMood,
      ),
    );
  }

  void _openMoodCard(MoodCard mood) {
    showExploreMoodSheet(
      context,
      _exploreMoodFor(
        mood.name,
        mood.query,
        mood.subtitle,
        mood.asset,
        mood.name,
      ),
    );
  }

  /// A square cover with its song underneath, as in a record shelf. Tapping
  /// it keeps the whole recent queue, so playback continues where it was.
  Widget _recentCoverCard(
    dynamic song,
    int index,
    List recents,
    double coverSize,
    Color titleColor,
    Color subtitleColor,
  ) {
    final title = song['title']?.toString() ?? '';
    final artist = song['artist']?.toString() ?? '';
    final image = song['highResImage'] ?? song['image'] ?? song['lowResImage'];
    return Semantics(
      button: true,
      label: artist.isEmpty ? title : '$title, $artist',
      child: SongGlassMenu(
        song: song,
        isRecentSong: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => audioHandler.playPlaylistSong(
            playlist: {
              'title': context.l10n?.recentlyPlayed ?? 'Recently Played',
              'list': recents,
            },
            songIndex: index,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: PlaylistArtwork(
                  playlistArtwork: image?.toString(),
                  playlistTitle: title,
                  size: coverSize,
                  cubeIcon: CupertinoIcons.music_note,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: titleColor,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: subtitleColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _playQuickPick(List<dynamic> songs, int index) async {
    if (songs.isEmpty) return;
    await audioHandler.playPlaylistSong(
      playlist: {'title': 'Quick Picks', 'list': songs},
      songIndex: index,
    );
  }

  /// Wide 16:9 clips under Top Picks. The first recent artist seeds the query,
  /// so the rail reflects what this listener actually plays; a cold install
  /// falls back to a general music-video search.
  Widget _buildMusicVideosSection() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final subColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.65)
        : const Color(0xFF8E8E93);
    final inset = _homeInset(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final wide = screenWidth >= 700;
    final width = wide
        ? ((screenWidth - 2 * inset + 12) / 3.2 - 12).clamp(200.0, 320.0)
        : (screenWidth * 0.64).clamp(210.0, 300.0);

    return ValueListenableBuilder<bool>(
      valueListenable: musicVideoEnabled,
      builder: (context, videosEnabled, _) {
        final future = _musicVideosFuture;
        if (!videosEnabled || future == null) {
          return const SizedBox.shrink();
        }
        return AsyncLoader<List<dynamic>>(
          future: future,
          builder: (context, data) {
            final videos = data.whereType<Map>().take(12).toList();
            if (videos.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _HomeSectionHeading(title: 'Music Videos', inset: inset),
                SizedBox(
                  height: width * 9 / 16 + 70,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(inset, 2, inset, 0),
                    clipBehavior: Clip.none,
                    itemCount: videos.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final video = videos[index];
                      final title = (video['title'] ?? '').toString().trim();
                      final artist =
                          (video['artist'] ?? video['videoAuthor'] ?? '')
                              .toString()
                              .trim();
                      final thumbnail =
                          [
                                video['image'],
                                video['highResImage'],
                                video['lowResImage'],
                              ]
                              .map((value) => value?.toString() ?? '')
                              .firstWhere(
                                (value) => value.isNotEmpty,
                                orElse: () => '',
                              );
                      final duration = video['duration'];
                      return SizedBox(
                        width: width,
                        child: SongGlassMenu(
                          song: video,
                          showLike: false,
                          showOffline: false,
                          showConvertToVideo: false,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _playMusicVideos(videos, index),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: SizedBox(
                                    width: width,
                                    height: width * 9 / 16,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (thumbnail.isNotEmpty)
                                          CachedNetworkImage(
                                            imageUrl: thumbnail,
                                            fit: BoxFit.cover,
                                            placeholder: (_, __) =>
                                                const ColoredBox(
                                                  color: Color(0xFF1C1C1E),
                                                ),
                                            errorWidget: (_, __, ___) =>
                                                const ColoredBox(
                                                  color: Color(0xFF1C1C1E),
                                                  child: Icon(
                                                    FluentIcons
                                                        .video_24_regular,
                                                    color: CupertinoColors
                                                        .systemGrey,
                                                  ),
                                                ),
                                          )
                                        else
                                          const ColoredBox(
                                            color: Color(0xFF1C1C1E),
                                            child: Icon(
                                              FluentIcons.video_24_regular,
                                              color: CupertinoColors.systemGrey,
                                            ),
                                          ),
                                        if (duration is int && duration > 0)
                                          Positioned(
                                            right: 6,
                                            bottom: 6,
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .shadow
                                                    .withValues(alpha: 0.72),
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                child: Text(
                                                  formatDuration(duration),
                                                  style: TextStyle(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurface,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        Center(
                                          child: Icon(
                                            FluentIcons.play_circle_24_filled,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withValues(alpha: 0.92),
                                            size: 34,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    height: 1.2,
                                    color: titleColor,
                                  ),
                                ),
                                if (artist.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: subColor,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _playMusicVideos(List<Map> videos, int index) async {
    if (videos.isEmpty) return;
    unawaited(
      audioHandler.playPlaylistSong(
        playlist: {'title': 'Music Videos', 'list': videos},
        songIndex: index,
      ),
    );
    if (!mounted) return;
    // The root navigator hosts the full player above the tab shell; the tab's
    // own navigator would tuck it under the dock.
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(NowPlayingRoute(child: const MornyePlayerScreen()));
  }

  Widget _buildArtistsSection() {
    return ValueListenableBuilder<List<Map>>(
      valueListenable: userLikedPlaylists,
      builder: (context, _, __) {
        final artists = getLikedArtistItems().take(12).toList();
        if (artists.isEmpty) return const SizedBox.shrink();
        return HomeArtistsRail(
          artists: artists,
          onArtistTap: (index) => _openArtist(artists[index]),
        );
      },
    );
  }

  void _openArtist(Map artist) {
    final id = (artist['ytid'] ?? artist['id'] ?? '').toString();
    if (id.isEmpty) return;
    context.push('/home/artist/${Uri.encodeComponent(id)}', extra: artist);
  }

  Widget _buildGenresSection() {
    return HomeGenres(
      onGenreTap: (genre) {
        // Queue the query for the search branch, then switch to it. The bridge
        // survives a cold SearchPage, so the results still appear.
        InlineSearchBridge.submit(genre);
        context.go('/search');
      },
    );
  }

  Widget _buildRecommendedSongsSection() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AsyncLoader<List<dynamic>>(
        future: _recommendedSongsFuture,
        builder: (context, data) {
          final songs = data.skip(_quickPickCount).toList();
          if (songs.isEmpty) return const SizedBox.shrink();
          return RecommendedSongsSection(
            title: context.l10n!.recommendedForYou,
            songs: songs,
            listKeyPrefix: 'home_recommended',
          );
        },
      ),
    );
  }

  Widget _buildCurrentMonthRecapSection() {
    return ValueListenableBuilder<bool>(
      valueListenable: wrappedEnabled,
      builder: (_, isEnabled, __) {
        if (!isEnabled) return const SizedBox.shrink();

        final currentMonthKey = listeningStatsMonthKey(DateTime.now());
        final monthStats = listeningStatsService.monthStats(currentMonthKey);
        final songs = listeningStatsService.monthTopSongs(currentMonthKey);
        final displayMinutes = monthDisplayMinutes(monthStats);
        if (displayMinutes <= 0 && songs.isEmpty) {
          return const SizedBox.shrink();
        }

        final previewSongs = songs.take(wrappedShareSongsLimit).toList();
        final periodLabel = formatMonthPeriodLabel(
          Localizations.localeOf(context),
          currentMonthKey,
        );

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(title: context.l10n!.timeMachine),
              ListeningRecapCard(
                periodLabel: periodLabel,
                minutes: displayMinutes,
                songs: previewSongs,
                onSongTap: (index) => _playRecapSongs(previewSongs, index),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () => context.push('/home/timeMachine'),
                    icon: const Icon(FluentIcons.arrow_right_24_regular),
                    label: Text(context.l10n!.listeningStats),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _playRecapSongs(
    List<Map<String, dynamic>> songs,
    int index,
  ) async {
    if (songs.isEmpty) return;
    await audioHandler.playPlaylistSong(
      playlist: {'title': context.l10n!.timeMachine, 'list': songs},
      songIndex: index,
    );
  }
}

/// Horizontal page margin. Tablets and landscape windows get the wider
/// inset Mornye uses, so shelves never hug a long edge.
double _homeInset(BuildContext context) {
  return MediaQuery.sizeOf(context).width >= 700 ? 24 : 16;
}

/// A compact shelf heading, quieter than the 22 px section titles used by
/// deeper library pages.
class _HomeSectionHeading extends StatelessWidget {
  const _HomeSectionHeading({required this.title, required this.inset});

  final String title;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 18, inset, 10),
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: isDark ? CupertinoColors.white : const Color(0xFF1C1C1E),
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
    );
  }
}
