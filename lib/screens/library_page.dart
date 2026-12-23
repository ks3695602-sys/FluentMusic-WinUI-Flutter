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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/search_bridge.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/listening_stats_utils.dart';
import 'package:musify/widgets/playlist_artwork.dart';
import 'package:musify/utilities/async_loader.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/offline_playlist_dialogs.dart';
import 'package:musify/utilities/playlist_dialogs.dart';
import 'package:musify/utilities/playlist_utils.dart';
import 'package:musify/widgets/chrome/fluent_page_header.dart';
import 'package:musify/widgets/confirmation_dialog.dart';
import 'package:musify/widgets/library/library_artists_grid.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/playlist_bar.dart';
import 'package:musify/widgets/section_header.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  _LibraryPageState createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  bool _showMore = false;

  @override
  Widget build(BuildContext context) {
    // Show offline mode message if there is no content
    if (offlineMode.value) {
      final hasUserContent =
          userPlaylistFolders.value.isNotEmpty ||
          userPlaylists.value.isNotEmpty ||
          userCustomPlaylists.value.isNotEmpty;
      final hasOfflinePlaylists = offlinePlaylistService.offlinePlaylists.value
          .any((p) => p is Map && !PlaylistUtils.isArtistPlaylist(p));
      final hasOfflineArtists = getLikedArtistItems(offlineOnly: true)
          .isNotEmpty;
      final hasOfflineSongs = userOfflineSongs.value.isNotEmpty;

      if (!hasUserContent &&
          !hasOfflinePlaylists &&
          !hasOfflineArtists &&
          !hasOfflineSongs) {
        final colorScheme = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(title: Text(context.l10n!.library)),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      FluentIcons.cloud_off_24_regular,
                      size: 40,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    context.l10n!.offlineMode,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n!.noOfflineLibraryContent,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: colorScheme.onSurfaceVariant),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: AnimatedBuilder(
          animation: Listenable.merge([
            pinnedPlaylistIds,
            offlineMode,
            userCustomPlaylists,
            userPlaylistFolders,
            offlinePlaylistService.offlinePlaylists,
            userLikedPlaylists,
            onlinePlaylists,
            userPlaylists,
            userOfflineSongs,
          ]),
          builder: (context, _) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: FluentPageHeaderDelegate(
                      title: context.l10n?.library ?? 'Library',
                      isDark: isDark,
                      horizontalInset: 0,
                      showBarTint: false,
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
                          icon: Icon(
                            CupertinoIcons.add,
                            color: titleColor,
                            size: 22,
                          ),
                          onPressed: () => showCreatePlaylistDialog(context),
                          semanticLabel: 'Create playlist',
                        ),
                      ],
                    ),
                  ),
                  SliverToBoxAdapter(child: _buildLibraryOverview()),
                  SliverToBoxAdapter(child: _buildLibraryShortcuts()),
                  SliverToBoxAdapter(child: _buildPlaylistRail()),
                  SliverToBoxAdapter(child: _buildMoreToggle()),
                  if (_showMore) ...[
                    SliverToBoxAdapter(
                      child: SectionHeader(
                        title: context.l10n?.playlists ?? 'Playlists',
                        icon: CupertinoIcons.music_albums,
                      ),
                    ),
                    ..._buildPinnedSlivers(),
                    ..._buildUserPlaylistsSlivers(),
                    if (!offlineMode.value) ..._buildLikedPlaylistsSlivers(),
                    ..._buildLikedArtistsSlivers(),
                  ],
                  const SliverMiniPlayerBottomSpace(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLibraryOverview() {
    final monthKey = listeningStatsMonthKey(DateTime.now());
    final minutes = monthDisplayMinutes(
      listeningStatsService.monthStats(monthKey),
    );
    final firstSeen = DateTime.fromMillisecondsSinceEpoch(firstSeenAt.value);
    final joined = MaterialLocalizations.of(context).formatMonthYear(firstSeen);
    final songs = listeningStatsService.monthTopSongs(
      monthKey,
      limit: wrappedCurrentMonthSongsLimit,
    );
    final artistPlays = <String, int>{};
    var totalPlays = 0;
    for (final song in songs) {
      final plays = song['playCount'] is num
          ? (song['playCount'] as num).toInt()
          : int.tryParse(song['playCount']?.toString() ?? '') ?? 0;
      totalPlays += plays;
      final artist = song['artist']?.toString().trim() ?? '';
      if (artist.isEmpty) continue;
      artistPlays[artist] = (artistPlays[artist] ?? 0) + plays;
    }
    final topEntry = artistPlays.isEmpty
        ? null
        : artistPlays.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final cardWidth = ((MediaQuery.sizeOf(context).width - 32) * 0.86).clamp(
      240.0,
      340.0,
    );
    final cardHeight = cardWidth / 1.586;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: SizedBox(
        height: cardHeight,
        child: ListView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          clipBehavior: Clip.none,
          children: [
            _statCard(
              width: cardWidth,
              label: 'Listening this month',
              value: '$minutes min',
              caption: 'Member since $joined',
              icon: CupertinoIcons.waveform,
              colors: const [Color(0xFF2C2C2E), Color(0xFF1C1C1E)],
            ),
            const SizedBox(width: 12),
            _statCard(
              width: cardWidth,
              label: 'Top artist',
              value: topEntry?.key ?? 'No one yet',
              caption: topEntry == null
                  ? 'Play something to discover yours'
                  : '${topEntry.value} plays this month',
              icon: CupertinoIcons.music_mic,
              colors: const [Color(0xFF2C2C2E), Color(0xFF1C1C1E)],
              valueSize: 26,
            ),
            const SizedBox(width: 12),
            _statCard(
              width: cardWidth,
              label: 'Plays this month',
              value: '$totalPlays',
              caption: '${songs.length} songs in rotation',
              icon: CupertinoIcons.play_circle_fill,
              colors: const [Color(0xFF1C1C1E), Color(0xFF161618)],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statCard({
    required double width,
    required String label,
    required String value,
    required String caption,
    required IconData icon,
    required List<Color> colors,
    double valueSize = 32,
  }) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: 18,
            top: 0,
            bottom: 0,
            child: Center(
              child: Icon(
                icon,
                size: 44,
                color: CupertinoColors.white.withValues(alpha: 0.82),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 44),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: CupertinoColors.white.withValues(alpha: 0.78),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: CupertinoColors.white,
                    fontSize: valueSize,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: CupertinoColors.white.withValues(alpha: 0.72),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylistRail() {
    final playlists = getPlaylistsNotInFolders();
    const tileSize = 150.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: context.l10n?.playlists ?? 'Playlists',
          icon: CupertinoIcons.music_albums,
          actionButton: IconButton(
            onPressed: () => showCreatePlaylistDialog(context),
            icon: const Icon(CupertinoIcons.add),
          ),
        ),
        SizedBox(
          height: 207,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 12),
            clipBehavior: Clip.none,
            itemCount: playlists.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              if (index == 0) {
                return SizedBox(
                  width: tileSize,
                  child: GestureDetector(
                    onTap: () => showCreatePlaylistDialog(context),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: tileSize,
                          height: tileSize,
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Icon(
                            CupertinoIcons.add,
                            size: 42,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'New playlist',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Start a collection',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final playlist = playlists[index - 1];
              final title = playlist['title']?.toString() ?? '';
              final id = playlist['ytid']?.toString() ?? '';
              return SizedBox(
                width: tileSize,
                child: GestureDetector(
                  onTap: () {
                    if (playlist['source'] == 'user-created' ||
                        playlist['source'] == 'user-youtube') {
                      context.push('/home/playlist/${Uri.encodeComponent(id)}');
                    } else if (id.isNotEmpty) {
                      context.push('/home/playlist/${Uri.encodeComponent(id)}');
                    }
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: PlaylistArtwork(
                          playlistArtwork:
                              (playlist['image'] ?? playlist['thumbnail'])
                                  ?.toString(),
                          playlistTitle: title,
                          size: tileSize,
                          cubeIcon: CupertinoIcons.music_note_list,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        playlist['isAlbum'] == true ? 'Album' : 'Playlist',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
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

  Widget _buildMoreToggle() {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => setState(() => _showMore = !_showMore),
        icon: Icon(
          _showMore ? CupertinoIcons.chevron_up : CupertinoIcons.ellipsis,
        ),
        label: Text(_showMore ? 'Less' : 'More'),
      ),
    );
  }

  Widget _buildLibraryShortcuts() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark
        ? CupertinoColors.white.withValues(alpha: 0.06)
        : const Color(0xFFF0F0F5);
    final divider = isDark
        ? CupertinoColors.white.withValues(alpha: 0.10)
        : const Color(0x14000000);
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          _shortcutRow(
            title: 'Downloads',
            subtitle:
                '${userOfflineSongs.value.length} songs available offline',
            icon: CupertinoIcons.arrow_down_circle_fill,
            color: const Color(0xFF0A84FF),
            onTap: () =>
                NavigationManager.router.go('/library/userSongs/offline'),
          ),
          Divider(height: 1, indent: 58, color: divider),
          _shortcutRow(
            title: 'Local Music',
            subtitle: 'Local music scanning is not available yet',
            icon: CupertinoIcons.music_note_list,
            color: const Color(0xFF30B566),
            onTap: () =>
                showToast(context, 'Local music scanning is not available yet'),
          ),
        ],
      ),
    );
  }

  Widget _shortcutRow({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: SizedBox(
        height: 68,
        child: Row(
          children: [
            const SizedBox(width: 14),
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, color: CupertinoColors.white, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? CupertinoColors.white
                          : const Color(0xFF1C1C1E),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              CupertinoIcons.chevron_right,
              size: 15,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 14),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildPinnedSlivers() {
    final ids = pinnedPlaylistIds.value;
    if (ids.isEmpty) return [];

    final isOff = offlineMode.value;
    final items = resolvePinnedPlaylists(ids).where((p) {
      return !isOff ||
          offlinePlaylistService.isPlaylistDownloaded(
            p['ytid']?.toString() ?? '',
          );
    }).toList();

    if (items.isEmpty) return [];

    return [
      SliverToBoxAdapter(
        child: SectionHeader(
          title: context.l10n!.pinnedPlaylists,
          icon: FluentIcons.pin_24_filled,
        ),
      ),
      _buildSliverPlaylistList(items),
    ];
  }

  List<Widget> _buildUserPlaylistsSlivers() {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isOffline = offlineMode.value;

    final rawOfflinePlaylists = offlinePlaylistService.offlinePlaylists.value;
    final visibleOfflinePlaylists = rawOfflinePlaylists
        .where((p) => p is Map && !PlaylistUtils.isArtistPlaylist(p))
        .toList();
    final folders = isOffline
        ? userPlaylistFolders.value
              .where(PlaylistUtils.folderHasOfflinePlaylists)
              .toList()
        : userPlaylistFolders.value;

    final offlinePlaylistsNotInFolders =
        PlaylistUtils.filterOfflinePlaylistsNotInFolders(
          visibleOfflinePlaylists,
          folders,
        );

    final offlineIdsNotInFolders = PlaylistUtils.offlinePlaylistIdsNotInFolders(
      visibleOfflinePlaylists,
      folders,
    );

    final allPlaylistsNotInFolders = getPlaylistsNotInFolders();
    final playlistsNotInFolders = PlaylistUtils.excludePlaylistsWithIds(
      allPlaylistsNotInFolders,
      offlineIdsNotInFolders,
    );

    final hasFolders = folders.isNotEmpty;
    final hasCustomPlaylists = playlistsNotInFolders.isNotEmpty;
    final hasLibraryContent = !isOffline || hasFolders || hasCustomPlaylists;

    final slivers = <Widget>[];

    if (hasLibraryContent) {
      if (!isOffline) {
        slivers.add(
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: isDark
                    ? CupertinoColors.white.withValues(alpha: 0.05)
                    : const Color(0xFF000000).withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark
                      ? CupertinoColors.white.withValues(alpha: 0.1)
                      : const Color(0xFF000000).withValues(alpha: 0.08),
                  width: 0.8,
                ),
              ),
              child: Column(
                children: [
                  PlaylistBar(
                    context.l10n!.recentlyPlayed,
                    onPressed: () => NavigationManager.router.go(
                      '/library/userSongs/recents',
                    ),
                    cubeIcon: CupertinoIcons.clock_fill,
                    showBuildActions: false,
                  ),
                  Divider(
                    color: isDark ? Colors.white10 : Colors.black12,
                    height: 1,
                    indent: 64,
                  ),
                  PlaylistBar(
                    context.l10n!.likedSongs,
                    onPressed: () =>
                        NavigationManager.router.go('/library/userSongs/liked'),
                    cubeIcon: CupertinoIcons.heart_fill,
                    showBuildActions: false,
                  ),
                  Divider(
                    color: isDark ? Colors.white10 : Colors.black12,
                    height: 1,
                    indent: 64,
                  ),
                  PlaylistBar(
                    context.l10n!.offlineSongs,
                    onPressed: () => NavigationManager.router.go(
                      '/library/userSongs/offline',
                    ),
                    cubeIcon: CupertinoIcons.arrow_down_circle_fill,
                    showBuildActions: false,
                  ),
                  Divider(
                    color: isDark ? Colors.white10 : Colors.black12,
                    height: 1,
                    indent: 64,
                  ),
                  PlaylistBar(
                    context.l10n!.radioStations,
                    onPressed: () =>
                        NavigationManager.router.go('/library/radioStations'),
                    cubeIcon: CupertinoIcons.antenna_radiowaves_left_right,
                    showBuildActions: false,
                  ),
                ],
              ),
            ),
          ),
        );
        slivers.add(
          SliverToBoxAdapter(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? CupertinoColors.white.withValues(alpha: 0.08)
                        : const Color(0xFF000000).withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: isDark
                          ? CupertinoColors.white.withValues(alpha: 0.16)
                          : const Color(0xFF000000).withValues(alpha: 0.10),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        CupertinoIcons.sparkles,
                        color: Color(0xFFFF2D55),
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Offline Cache Ready',
                        style: TextStyle(
                          color: isDark
                              ? CupertinoColors.white
                              : const Color(0xFF1C1C1E),
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }

      if (hasFolders || hasCustomPlaylists) {
        slivers.add(
          SliverToBoxAdapter(
            child: SectionHeader(
              title: context.l10n!.customPlaylists,
              icon: CupertinoIcons.music_albums,
              actionButton: isOffline
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          onPressed: _showCreateFolderDialog,
                          icon: Icon(
                            CupertinoIcons.folder_badge_plus,
                            color: isDark
                                ? CupertinoColors.white
                                : const Color(0xFF1C1C1E),
                            size: 20,
                          ),
                          tooltip: context.l10n!.createFolder,
                        ),
                        IconButton(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          onPressed: () => showCreatePlaylistDialog(context),
                          icon: Icon(
                            CupertinoIcons.add,
                            color: isDark
                                ? CupertinoColors.white
                                : const Color(0xFF1C1C1E),
                            size: 20,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        );
      }

      if (hasFolders) {
        slivers.add(_buildFolderSliverList(folders, hasCustomPlaylists));
      }
      if (hasCustomPlaylists) {
        slivers.add(
          _buildSliverPlaylistList(playlistsNotInFolders, hasItemsBefore: true),
        );
      }
    }

    final offlinePlaylists = offlinePlaylistsNotInFolders;

    if (offlinePlaylists.isNotEmpty) {
      slivers
        ..add(
          SliverToBoxAdapter(
            child: SectionHeader(
              title: context.l10n!.offlinePlaylists,
              icon: FluentIcons.cloud_off_24_filled,
            ),
          ),
        )
        ..add(
          _buildSliverPlaylistList(offlinePlaylists, isOfflinePlaylists: true),
        );
    }

    if (!offlineMode.value && userPlaylists.value.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: Column(
            children: [
              SectionHeader(
                title: context.l10n!.addedPlaylists,
                icon: FluentIcons.add_circle_24_filled,
                actionButton: IconButton(
                  padding: const EdgeInsets.only(right: 5),
                  onPressed: () => showCreatePlaylistDialog(context),
                  icon: Icon(
                    FluentIcons.add_24_regular,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              AsyncLoader<List<dynamic>>(
                future: getUserPlaylistsNotInFolders(),
                emptyWidget: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    context.l10n!.noPlaylistsAdded,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                builder: _buildPlaylistListView,
              ),
            ],
          ),
        ),
      );
    }

    return slivers;
  }

  List<Widget> _buildLikedPlaylistsSlivers() {
    final likedPlaylists = getLikedPlaylistItems();
    if (likedPlaylists.isEmpty) return [];
    return [
      SliverToBoxAdapter(
        child: SectionHeader(
          title: context.l10n!.likedPlaylists,
          icon: FluentIcons.heart_24_filled,
        ),
      ),
      _buildSliverPlaylistList(likedPlaylists),
    ];
  }

  List<Widget> _buildLikedArtistsSlivers() {
    final likedArtists = getLikedArtistItems(offlineOnly: offlineMode.value);
    if (likedArtists.isEmpty) return [];
    return [
      SliverToBoxAdapter(
        child: LibraryArtistsGrid(
          artists: likedArtists,
          onArtistTap: (artist) {
            final id = (artist['ytid'] ?? artist['id'] ?? '').toString();
            if (id.isEmpty) return;
            context.push(
              NavigationManager.artistPath(context, id),
              extra: artist,
            );
          },
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 10)),
    ];
  }

  Widget _buildSliverPlaylistList(
    List playlists, {
    bool isOfflinePlaylists = false,
    bool hasItemsAfter = false,
    bool hasItemsBefore = false,
  }) {
    return SliverPadding(
      padding: hasItemsAfter ? EdgeInsets.zero : commonListViewBottomPadding,
      sliver: SliverList.builder(
        itemCount: playlists.length,
        itemBuilder: (BuildContext context, index) {
          final playlist = playlists[index];
          final isArtist = playlist['source']?.toString() == 'youtube-artist';
          final borderRadius = getItemBorderRadius(
            index,
            playlists.length,
            hasItemsBefore: hasItemsBefore,
            hasItemsAfter: hasItemsAfter,
          );
          return PlaylistBar(
            key: listItemKey('library_playlist', index, playlist),
            playlist['title'],
            playlistId: playlist['ytid'],
            playlistArtwork: playlist['image'],
            cubeIcon: isArtist
                ? FluentIcons.person_24_filled
                : FluentIcons.text_bullet_list_24_filled,
            isAlbum: isArtist ? false : playlist['isAlbum'],
            playlistData:
                isArtist ||
                    playlist['source'] == 'user-created' ||
                    playlist['source'] == 'user-youtube' ||
                    isOfflinePlaylists
                ? playlist
                : null,
            onDelete:
                playlist['source'] == 'user-created' ||
                    playlist['source'] == 'user-youtube' ||
                    isOfflinePlaylists
                ? () => isOfflinePlaylists
                      ? _showRemoveOfflinePlaylistDialog(playlist)
                      : _showRemovePlaylistDialog(playlist)
                : null,
            borderRadius: borderRadius,
          );
        },
      ),
    );
  }

  Widget _buildFolderSliverList(List folders, bool hasPlaylistsAfter) {
    return SliverList.builder(
      itemCount: folders.length,
      itemBuilder: (BuildContext context, index) {
        final folder = folders[index];
        final isLastFolder = index == folders.length - 1;
        final borderRadius = isLastFolder && !hasPlaylistsAfter
            ? commonCustomBarRadiusLast
            : BorderRadius.zero;
        return PlaylistBar(
          folder['name'],
          playlistData: folder,
          borderRadius: borderRadius,
          onDelete: () => _showDeleteFolderDialog(folder),
        );
      },
    );
  }

  Widget _buildPlaylistListView(
    BuildContext context,
    List playlists, {
    bool isOfflinePlaylists = false,
    bool hasItemsAfter = false,
    bool hasItemsBefore = false,
  }) {
    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: playlists.length,
      padding: hasItemsAfter ? EdgeInsets.zero : commonListViewBottomPadding,
      itemBuilder: (BuildContext context, index) {
        final playlist = playlists[index];
        final borderRadius = getItemBorderRadius(
          index,
          playlists.length,
          hasItemsBefore: hasItemsBefore,
          hasItemsAfter: hasItemsAfter,
        );
        return PlaylistBar(
          key: listItemKey('library_playlist', index, playlist),
          playlist['title'],
          playlistId: playlist['ytid'],
          playlistArtwork: playlist['image'],
          isAlbum: playlist['isAlbum'],
          playlistData:
              playlist['source'] == 'user-created' ||
                  playlist['source'] == 'user-youtube' ||
                  isOfflinePlaylists
              ? playlist
              : null,
          onDelete:
              playlist['source'] == 'user-created' ||
                  playlist['source'] == 'user-youtube' ||
                  isOfflinePlaylists
              ? () => isOfflinePlaylists
                    ? _showRemoveOfflinePlaylistDialog(playlist)
                    : _showRemovePlaylistDialog(playlist)
              : null,
          borderRadius: borderRadius,
        );
      },
    );
  }

  void _showRemoveOfflinePlaylistDialog(Map playlist) {
    final playlistId = playlist['ytid']?.toString() ?? '';
    if (playlistId.isEmpty) return;
    showRemoveOfflinePlaylistDialog(context, playlistId);
  }

  void _showRemovePlaylistDialog(Map playlist) => showDialog(
    context: context,
    builder: (BuildContext context) {
      return ConfirmationDialog(
        confirmationMessage: context.l10n!.removePlaylistQuestion,
        submitMessage: context.l10n!.remove,
        onCancel: () {
          Navigator.of(context).pop();
        },
        onSubmit: () {
          Navigator.of(context).pop();

          final playlistId = playlist['ytid']?.toString() ?? '';

          if (playlistId.isEmpty) {
            logger.log('Playlist ID is missing, cannot remove playlist.');
            showToast(context, context.l10n!.error);
            return;
          }

          removeUserPlaylistEntry(playlist);
          if (offlinePlaylistService.isPlaylistDownloaded(playlistId)) {
            unawaited(offlinePlaylistService.removeOfflinePlaylist(playlistId));
          }
        },
      );
    },
  );

  void _showCreateFolderDialog() => showDialog(
    context: context,
    builder: (BuildContext context) {
      var folderName = '';
      final colorScheme = Theme.of(context).colorScheme;

      return AlertDialog(
        icon: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            FluentIcons.folder_add_24_regular,
            color: colorScheme.primary,
            size: 32,
          ),
        ),
        title: Text(
          context.l10n!.createFolder,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: TextField(
          decoration: InputDecoration(
            labelText: context.l10n!.folderName,
            hintText: context.l10n!.newFolder,
            prefixIcon: Icon(
              FluentIcons.folder_20_regular,
              color: colorScheme.onSurfaceVariant,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            filled: true,
            fillColor: colorScheme.surfaceContainerLow,
          ),
          onChanged: (value) {
            folderName = value;
          },
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: <Widget>[
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: colorScheme.outline),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(context.l10n!.cancel),
          ),
          FilledButton.icon(
            onPressed: () {
              if (folderName.trim().isNotEmpty) {
                final result = createPlaylistFolder(folderName.trim(), context);
                showToast(context, result);
              } else {
                showToast(context, context.l10n!.enterFolderName);
              }
              Navigator.pop(context);
            },
            icon: const Icon(FluentIcons.add_20_regular),
            label: Text(context.l10n!.create),
          ),
        ],
      );
    },
  );

  void _showDeleteFolderDialog(Map folder) => showDialog(
    context: context,
    builder: (BuildContext context) {
      return ConfirmationDialog(
        confirmationMessage: context.l10n!.deleteFolderQuestion,
        submitMessage: context.l10n!.delete,
        onCancel: () {
          Navigator.of(context).pop();
        },
        onSubmit: () {
          final result = deletePlaylistFolder(folder['id'], context);
          Navigator.of(context).pop();
          showToast(context, result);
        },
      );
    },
  );
}
