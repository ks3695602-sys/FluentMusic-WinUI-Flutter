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
import 'package:hive_flutter/hive_flutter.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/database/radio_stations.db.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/models/radio_model.dart';
import 'package:musify/mornye_player/routes/now_playing_route.dart';
import 'package:musify/mornye_player/screens/mornye_player_screen.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/lyrics_manager.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/search_bridge.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/app_utils.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/formatter.dart';
import 'package:musify/widgets/artist_bar.dart';
import 'package:musify/widgets/explore/explore_feed_view.dart';
import 'package:musify/widgets/glass/glass_sheet_style.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/playlist_bar.dart';
import 'package:musify/widgets/radio_station_card.dart';
import 'package:musify/widgets/section_title.dart';
import 'package:musify/widgets/song_bar.dart';
import 'package:musify/widgets/song_glass_menu.dart';

/// Explore owns the search branch. With no query it shows the discovery feed;
/// a query from the dock's inline search replaces it with results.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  _SearchPageState createState() => _SearchPageState();
}

// Global ValueNotifier for search history to make it reactive
final ValueNotifier<List> searchHistoryNotifier = ValueNotifier<List>(
  Hive.box('user').get('searchHistory', defaultValue: []),
);

void reloadSearchHistoryFromStorage() {
  searchHistoryNotifier.value = Hive.box('user')
      .get('searchHistory', defaultValue: []);
}

/// The three top-level search panes.
///
/// Music is the default because most searches look for a track. Lyrics uses
/// the existing lyrics catalogue for a read-only search, and Videos owns a
/// completely independent query/result state.
enum _SearchTab { music, lyrics, videos }

extension _SearchTabLabels on _SearchTab {
  String get label => switch (this) {
    _SearchTab.music => 'Music',
    _SearchTab.lyrics => 'Lyrics',
    _SearchTab.videos => 'Videos',
  };

  String get scopeLabel => switch (this) {
    _SearchTab.music => 'music',
    _SearchTab.lyrics => 'lyrics',
    _SearchTab.videos => 'videos',
  };
}

class _SearchPageState extends State<SearchPage> {
  final ValueNotifier<bool> _fetchingSongs = ValueNotifier(false);
  int maxSongsInList = 15;
  String _query = '';
  List<dynamic> _songsSearchResult = [];
  List<dynamic> _videosSearchResult = [];
  List<Map<String, dynamic>> _artistsSearchResult = [];
  List<dynamic> _albumsSearchResult = [];
  List<dynamic> _playlistsSearchResult = [];
  List<RadioStation> _radioStationsSearchResult = [];
  int _latestSearchRequest = 0;
  _SearchTab _selectedTab = _SearchTab.music;

  // Lyrics has its own catalogue request so switching back from Videos never
  // refetches or replaces the music result state.
  final LyricsManager _lyricsManager = LyricsManager();
  final TextEditingController _lyricsSearchController = TextEditingController();
  final FocusNode _lyricsSearchFocusNode = FocusNode();
  final ValueNotifier<bool> _fetchingLyrics = ValueNotifier(false);
  List<LyricsSearchResult> _lyricsSearchResult = [];
  String _lyricsResultQuery = '';
  bool _lyricsSearchPerformed = false;
  int _latestLyricsRequest = 0;

  // The Videos tab owns its own query and results so searching YouTube clips
  // never replaces the music search behind the other tabs.
  final TextEditingController _videoSearchController = TextEditingController();
  final FocusNode _videoSearchFocusNode = FocusNode();
  final ValueNotifier<bool> _fetchingVideos = ValueNotifier(false);
  List<dynamic> _youtubeVideoResults = [];
  String _videoTabQuery = '';
  bool _videoSearchPerformed = false;

  List<dynamic> get _visibleVideoResults =>
      _videoSearchPerformed ? _youtubeVideoResults : _videosSearchResult;

  bool get _isExploring => _query.trim().isEmpty;

  @override
  void initState() {
    super.initState();
    musicVideoEnabled.addListener(_onMusicVideosSettingChanged);
    InlineSearchBridge.request.addListener(_handleInlineSearch);
    InlineSearchBridge.clearRequest.addListener(_handleInlineClear);
    // Consume a query that was typed in the bar while this branch was cold.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pending = InlineSearchBridge.takePending();
      if (pending != null) {
        unawaited(_submitSearch(pending));
        return;
      }
      if (InlineSearchBridge.takeClearRequest()) _resetToExplore();
    });
  }

  void _onMusicVideosSettingChanged() {
    if (!mounted) return;
    if (musicVideoEnabled.value) {
      setState(() {});
      if (!_isExploring && _query.trim().isNotEmpty) {
        unawaited(_refreshVideosForCurrentQuery());
      }
      return;
    }
    setState(() {
      _videosSearchResult = [];
      if (_selectedTab == _SearchTab.videos) {
        _selectedTab = _SearchTab.music;
      }
      _clearVideoSearchResults();
    });
  }

  /// Re-fetches the music-tab video results after the listener turns music
  /// videos back on, so the Videos pane is not left empty.
  Future<void> _refreshVideosForCurrentQuery() async {
    if (!musicVideoEnabled.value) return;
    final query = _query.trim();
    if (query.isEmpty) return;
    final requestId = _latestSearchRequest;
    try {
      final videos = await fetchMusicVideos(query);
      if (!mounted ||
          !musicVideoEnabled.value ||
          requestId != _latestSearchRequest) {
        return;
      }
      setState(() => _videosSearchResult = videos);
    } catch (e, stackTrace) {
      logger.log(
        'Error while searching online videos',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  void _handleInlineSearch() {
    final pending = InlineSearchBridge.takePending();
    if (pending == null || !mounted) return;
    unawaited(_submitSearch(pending));
  }

  void _handleInlineClear() {
    if (!InlineSearchBridge.takeClearRequest() || !mounted) return;
    if (_isExploring) return;
    _resetToExplore();
  }

  Future<void> _submitSearch([String? query]) async {
    final nextQuery = (query ?? _query).trim();
    if (!mounted) return;

    if (nextQuery.isEmpty) {
      _resetToExplore();
      return;
    }

    setState(() => _query = nextQuery);
    await search();
  }

  void _resetToExplore() {
    _latestSearchRequest++;
    _query = '';
    _songsSearchResult = [];
    _videosSearchResult = [];
    _artistsSearchResult = [];
    _albumsSearchResult = [];
    _playlistsSearchResult = [];
    _radioStationsSearchResult = [];
    _selectedTab = _SearchTab.music;
    _fetchingSongs.value = false;
    _latestLyricsRequest++;
    _lyricsSearchResult = [];
    _lyricsResultQuery = '';
    _lyricsSearchPerformed = false;
    _fetchingLyrics.value = false;
    _lyricsSearchController.clear();
    _lyricsSearchFocusNode.unfocus();
    _clearVideoSearchResults();
    FocusManager.instance.primaryFocus?.unfocus();
    // The dock owns its own field; ask it to collapse back to the pill.
    InlineSearchBridge.requestCollapse();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    musicVideoEnabled.removeListener(_onMusicVideosSettingChanged);
    InlineSearchBridge.request.removeListener(_handleInlineSearch);
    InlineSearchBridge.clearRequest.removeListener(_handleInlineClear);
    _fetchingSongs.dispose();
    _fetchingLyrics.dispose();
    _fetchingVideos.dispose();
    _lyricsSearchController.dispose();
    _lyricsSearchFocusNode.dispose();
    _videoSearchController.dispose();
    _videoSearchFocusNode.dispose();
    super.dispose();
  }

  Future<void> search() async {
    final query = _query.trim();
    final requestId = ++_latestSearchRequest;

    if (query.isEmpty) {
      _songsSearchResult = [];
      _videosSearchResult = [];
      _artistsSearchResult = [];
      _albumsSearchResult = [];
      _playlistsSearchResult = [];
      _radioStationsSearchResult = [];
      _fetchingSongs.value = false;
      _clearVideoSearchResults();
      if (mounted) setState(() {});
      return;
    }
    _fetchingSongs.value = true;
    _clearVideoSearchResults();

    _songsSearchResult = [];
    _videosSearchResult = [];
    _artistsSearchResult = [];
    _albumsSearchResult = [];
    _playlistsSearchResult = [];
    _radioStationsSearchResult = radioStationsDB
        .where(
          (station) =>
              station.name.toLowerCase().contains(query.toLowerCase()) ||
              (station.genre?.toLowerCase().contains(query.toLowerCase()) ??
                  false),
        )
        .toList();
    if (mounted) setState(() {});

    if (!searchHistoryNotifier.value.contains(query)) {
      final updatedHistory = List.from(searchHistoryNotifier.value)
        ..insert(0, query);
      searchHistoryNotifier.value = updatedHistory;
      unawaited(addOrUpdateData<List>('user', 'searchHistory', updatedHistory));
    }

    try {
      final artistsFuture = searchArtists(query);

      Future<void> publishSongs() async {
        try {
          var songs = await fetchSongsList(query);
          if (!mounted || requestId != _latestSearchRequest) return;

          if (songs.isEmpty) {
            final artists = await artistsFuture;
            if (!mounted || requestId != _latestSearchRequest) return;
            if (_artistsSearchResult.isEmpty) {
              _artistsSearchResult = artists
                  .whereType<Map>()
                  .map(Map<String, dynamic>.from)
                  .toList();
            }
            if (_artistsSearchResult.isNotEmpty) {
              songs = await _fetchSongsForResolvedArtist(query);
            }
          }

          if (!mounted || requestId != _latestSearchRequest) return;
          final prioritized = _prioritizeStudioTracks(songs, query);
          setState(() => _songsSearchResult = prioritized);
        } catch (e, stackTrace) {
          logger.log(
            'Error while searching online songs',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }

      Future<void> publishVideos() async {
        // The listener switched music videos off: no request, no results.
        if (!musicVideoEnabled.value) return;
        try {
          final videos = await fetchMusicVideos(query);
          if (!mounted ||
              requestId != _latestSearchRequest ||
              !musicVideoEnabled.value) {
            return;
          }
          setState(() => _videosSearchResult = videos);
        } catch (e, stackTrace) {
          logger.log(
            'Error while searching online videos',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }

      Future<void> publishArtists() async {
        try {
          final artists = await artistsFuture;
          if (!mounted || requestId != _latestSearchRequest) return;
          setState(() {
            _artistsSearchResult = artists
                .whereType<Map>()
                .map(Map<String, dynamic>.from)
                .toList();
          });
        } catch (e, stackTrace) {
          logger.log(
            'Error while searching online artists',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }

      Future<void> publishAlbums() async {
        try {
          final albums = await getPlaylists(query: query, type: 'album');
          if (!mounted || requestId != _latestSearchRequest) return;
          setState(() => _albumsSearchResult = albums);
        } catch (e, stackTrace) {
          logger.log(
            'Error while searching online albums',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }

      Future<void> publishPlaylists() async {
        try {
          final playlists = await getPlaylists(query: query, type: 'playlist');
          if (!mounted || requestId != _latestSearchRequest) return;
          setState(() => _playlistsSearchResult = playlists);
        } catch (e, stackTrace) {
          logger.log(
            'Error while searching online playlists',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }

      await Future.wait([
        publishSongs(),
        publishVideos(),
        publishArtists(),
        publishAlbums(),
        publishPlaylists(),
      ]);
    } catch (e, stackTrace) {
      logger.log(
        'Error while searching online songs',
        error: e,
        stackTrace: stackTrace,
      );
    } finally {
      if (requestId == _latestSearchRequest) {
        _fetchingSongs.value = false;
        if (mounted) setState(() {});
      }
    }
  }

  Future<List<dynamic>> _fetchSongsForResolvedArtist(String query) async {
    final artistName = _artistsSearchResult.first['title']?.toString().trim();
    if (artistName == null || artistName.isEmpty) return [];

    final fallbackQueries = <String>{
      if (artistName.toLowerCase() != query.trim().toLowerCase()) artistName,
      '$artistName songs',
      '$artistName music',
    };

    for (final fallbackQuery in fallbackQueries) {
      final songs = await fetchSongsList(fallbackQuery);
      if (songs.isNotEmpty) return songs;
    }

    return [];
  }

  @override
  Widget build(BuildContext context) {
    if (_isExploring) {
      return ValueListenableBuilder<List>(
        valueListenable: searchHistoryNotifier,
        builder: (context, history, _) {
          final recent = history
              .map((item) => item.toString().trim())
              .where((item) => item.isNotEmpty)
              .take(8)
              .toList(growable: false);
          return ValueListenableBuilder<bool>(
            valueListenable: InlineSearchBridge.active,
            builder: (context, searchActive, _) => ExploreFeedView(
              recentSearches: recent,
              onSearch: (query) => unawaited(_submitSearch(query)),
              searchActive: searchActive,
            ),
          );
        },
      );
    }

    return _buildResultsPage(context);
  }

  Widget _buildResultsPage(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    final primaryColor = Theme.of(context).colorScheme.primary;

    final headerQuery = switch (_selectedTab) {
      _SearchTab.music => _query,
      _SearchTab.lyrics => _lyricsSearchPerformed ? _lyricsResultQuery : _query,
      _SearchTab.videos => _videoSearchPerformed ? _videoTabQuery : _query,
    };
    final headerFetching = switch (_selectedTab) {
      _SearchTab.music => _fetchingSongs,
      _SearchTab.lyrics => _fetchingLyrics,
      _SearchTab.videos => _fetchingVideos,
    };

    return GlassScaffold(
      contentAwareBrightness: true,
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, topPadding + 10, 16, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SearchResultsHeader(
              query: headerQuery,
              fetching: headerFetching,
              onBack: _resetToExplore,
            ),
            const SizedBox(height: 14),
            ValueListenableBuilder<String>(
              valueListenable: liquidGlassQualitySetting,
              builder: (context, qualityName, _) =>
                  ValueListenableBuilder<bool>(
                    valueListenable: musicVideoEnabled,
                    builder: (context, videosEnabled, _) {
                      final tabs = videosEnabled
                          ? _SearchTab.values
                          : const [_SearchTab.music, _SearchTab.lyrics];
                      final selectedIndex = tabs.indexOf(_selectedTab);
                      return GlassSegmentedControl(
                        segments: [
                          for (final tab in tabs)
                            GlassSegment(label: tab.label, id: tab.name),
                        ],
                        selectedIndex: selectedIndex < 0 ? 0 : selectedIndex,
                        onSegmentSelected: (index) => _selectTab(tabs[index]),
                        height: 40,
                        labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                        useOwnLayer: true,
                        quality: parseGlassQuality(qualityName),
                      );
                    },
                  ),
            ),
            if (_selectedTab == _SearchTab.videos) ...[
              const SizedBox(height: 12),
              _buildScopedSearchField(
                controller: _videoSearchController,
                focusNode: _videoSearchFocusNode,
                placeholder: 'Search YouTube videos',
                onSubmitted: _submitVideoSearch,
              ),
              if (_videoSearchPerformed) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: GlassChip(
                    label: 'Show related videos',
                    onTap: _clearVideoSearch,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    labelStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
            if (_selectedTab == _SearchTab.lyrics) ...[
              const SizedBox(height: 12),
              _buildScopedSearchField(
                controller: _lyricsSearchController,
                focusNode: _lyricsSearchFocusNode,
                placeholder: 'Search lyrics by song or artist',
                onSubmitted: _submitLyricsSearch,
              ),
            ],
            const SizedBox(height: 12),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: switch (_selectedTab) {
                _SearchTab.lyrics => _buildLyricsResults(context, primaryColor),
                _SearchTab.music || _SearchTab.videos =>
                  _hasResultsForSelectedTab
                      ? _buildSearchResults(context, primaryColor)
                      : _SearchResultsEmpty(
                          query:
                              _selectedTab == _SearchTab.videos &&
                                  _videoSearchPerformed
                              ? _videoTabQuery
                              : _query,
                          fetching: _selectedTab == _SearchTab.videos
                              ? _fetchingVideos
                              : _fetchingSongs,
                          scope: _selectedTab.scopeLabel,
                        ),
              },
            ),
            const MiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }

  bool get _hasResults =>
      _songsSearchResult.isNotEmpty ||
      _videosSearchResult.isNotEmpty ||
      _artistsSearchResult.isNotEmpty ||
      _albumsSearchResult.isNotEmpty ||
      _playlistsSearchResult.isNotEmpty ||
      _radioStationsSearchResult.isNotEmpty;

  bool get _hasResultsForSelectedTab {
    switch (_selectedTab) {
      case _SearchTab.music:
        return _songsSearchResult.isNotEmpty ||
            _artistsSearchResult.isNotEmpty ||
            _albumsSearchResult.isNotEmpty ||
            _playlistsSearchResult.isNotEmpty ||
            _radioStationsSearchResult.isNotEmpty;
      case _SearchTab.lyrics:
        return _lyricsSearchResult.isNotEmpty;
      case _SearchTab.videos:
        return _visibleVideoResults.isNotEmpty;
    }
  }

  /// Switches pane without clearing any pane's query or results.
  void _selectTab(_SearchTab tab) {
    if (tab == _SearchTab.videos && !musicVideoEnabled.value) return;
    if (tab == _selectedTab) return;
    setState(() => _selectedTab = tab);

    // Seed the Lyrics pane with the music query the first time it opens;
    // afterwards the pane keeps its own query and results.
    if (tab == _SearchTab.lyrics &&
        !_lyricsSearchPerformed &&
        _lyricsSearchController.text.trim().isEmpty) {
      final seed = _query.trim();
      if (seed.isNotEmpty) {
        _lyricsSearchController.text = seed;
        unawaited(_searchLyricsFor(seed));
      }
    }
  }

  Widget _buildScopedSearchField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String placeholder,
    required ValueChanged<String> onSubmitted,
  }) {
    final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final hintColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.55)
        : const Color(0xFF8E8E93);

    return CupertinoSearchTextField(
      controller: controller,
      focusNode: focusNode,
      placeholder: placeholder,
      onSubmitted: onSubmitted,
      style: TextStyle(color: textColor, fontSize: 15),
      placeholderStyle: TextStyle(color: hintColor, fontSize: 15),
      backgroundColor: isDark
          ? CupertinoColors.white.withValues(alpha: 0.08)
          : CupertinoColors.black.withValues(alpha: 0.045),
      prefixIcon: Icon(CupertinoIcons.search, size: 18, color: hintColor),
      suffixIcon: Icon(
        CupertinoIcons.xmark_circle_fill,
        size: 16,
        color: hintColor,
      ),
    );
  }

  Future<void> _submitLyricsSearch(String rawQuery) async {
    final query = rawQuery.trim();
    _lyricsSearchFocusNode.unfocus();
    if (query.isEmpty) {
      _latestLyricsRequest++;
      _fetchingLyrics.value = false;
      setState(() {
        _lyricsSearchResult = [];
        _lyricsResultQuery = '';
        _lyricsSearchPerformed = false;
      });
      return;
    }
    await _searchLyricsFor(query);
  }

  Future<void> _searchLyricsFor(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) return;

    final requestId = ++_latestLyricsRequest;
    setState(() {
      _lyricsResultQuery = query;
      _lyricsSearchPerformed = true;
      _lyricsSearchResult = [];
    });
    _fetchingLyrics.value = true;

    try {
      final results = await _lyricsManager.searchLyrics(query);
      if (!mounted || requestId != _latestLyricsRequest) return;
      setState(() => _lyricsSearchResult = results);
    } catch (e, stackTrace) {
      logger.log(
        'Error searching lyrics catalogue',
        error: e,
        stackTrace: stackTrace,
      );
    } finally {
      if (mounted && requestId == _latestLyricsRequest) {
        _fetchingLyrics.value = false;
      }
    }
  }

  Widget _buildLyricsResults(BuildContext context, Color primaryColor) {
    if (!_lyricsSearchPerformed) {
      return _SearchResultsEmpty(
        query: _query,
        fetching: _fetchingLyrics,
        scope: 'lyrics',
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: _fetchingLyrics,
      builder: (context, loading, _) {
        if (loading && _lyricsSearchResult.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: CupertinoTheme(
                data: CupertinoThemeData(brightness: Brightness.dark),
                child: CupertinoActivityIndicator(radius: 11),
              ),
            ),
          );
        }
        if (_lyricsSearchResult.isEmpty) {
          return _SearchResultsEmpty(
            query: _lyricsResultQuery,
            fetching: _fetchingLyrics,
            scope: 'lyrics',
          );
        }

        final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
        final results = _lyricsSearchResult;
        return Column(
          key: ValueKey('lyrics-${_lyricsResultQuery}-${results.length}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(
              'Lyrics',
              primaryColor,
              icon: FluentIcons.text_quote_24_filled,
            ),
            for (var index = 0; index < results.length; index++)
              _buildLyricsResultCard(
                context,
                results[index],
                getItemBorderRadius(index, results.length),
                isDark,
              ),
          ],
        );
      },
    );
  }

  Widget _buildLyricsResultCard(
    BuildContext context,
    LyricsSearchResult result,
    BorderRadius borderRadius,
    bool isDark,
  ) {
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final subColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.62)
        : const Color(0xFF8E8E93);
    final accent = Theme.of(context).colorScheme.primary;
    final album = result.album;
    final details = [
      result.artist,
      if (album != null && album.isNotEmpty) album,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Material(
          color: isDark
              ? CupertinoColors.white.withValues(alpha: 0.06)
              : CupertinoColors.white.withValues(alpha: 0.74),
          child: InkWell(
            onTap: () => _showLyricsPreview(result),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                    ),
                    child: Icon(
                      FluentIcons.text_quote_24_filled,
                      size: 20,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                result.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                  color: titleColor,
                                ),
                              ),
                            ),
                            if (result.isSynced) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'Synced',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          details,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: subColor),
                        ),
                        if (result.preview.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            result.preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: subColor.withValues(alpha: 0.82),
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    CupertinoIcons.chevron_forward,
                    size: 14,
                    color: subColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showLyricsPreview(LyricsSearchResult result) {
    return GlassModalSheet.show<void>(
      context: context,
      detents: const {GlassSheetDetent.large},
      settings: glassSheetSettings(context),
      builder: (sheetContext) {
        final labelColor = glassSheetLabelColor(sheetContext);
        final subtitleColor = glassSheetSubtitleColor(sheetContext);
        final album = result.album;
        final details = [
          result.artist,
          if (album != null && album.isNotEmpty) album,
          result.source,
        ].join(' · ');

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  result.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    color: labelColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  details,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: subtitleColor),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: SelectableText(
                      result.text.isEmpty
                          ? 'No lyrics text available for this result.'
                          : result.text,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.6,
                        color: labelColor.withValues(alpha: 0.92),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _submitVideoSearch(String rawQuery) async {
    if (!musicVideoEnabled.value) return;
    final query = rawQuery.trim();
    if (query.isEmpty) {
      _clearVideoSearch();
      return;
    }

    setState(() {
      _videoTabQuery = query;
      _videoSearchPerformed = true;
      _youtubeVideoResults = [];
    });
    _fetchingVideos.value = true;

    try {
      final results = await searchYouTubeVideos(query);
      if (!mounted || _videoTabQuery != query) return;
      setState(() => _youtubeVideoResults = results);
    } catch (e, stackTrace) {
      logger.log(
        'Error searching YouTube videos',
        error: e,
        stackTrace: stackTrace,
      );
    } finally {
      if (mounted && _videoTabQuery == query) {
        _fetchingVideos.value = false;
      }
    }
  }

  void _clearVideoSearchResults() {
    _videoTabQuery = '';
    _videoSearchPerformed = false;
    _youtubeVideoResults = [];
    _fetchingVideos.value = false;
    _videoSearchController.clear();
  }

  void _clearVideoSearch() {
    _videoSearchFocusNode.unfocus();
    if (!mounted) return;
    setState(_clearVideoSearchResults);
  }

  Widget _buildSearchResults(BuildContext context, Color primaryColor) {
    final widgets = <Widget>[];

    final showArtists = _selectedTab == _SearchTab.music;
    final showSongs = _selectedTab == _SearchTab.music;
    final showVideos =
        _selectedTab == _SearchTab.videos && musicVideoEnabled.value;
    final showPlaylists = _selectedTab == _SearchTab.music;
    final showRadio = _selectedTab == _SearchTab.music;
    final videoResults = _selectedTab == _SearchTab.videos
        ? _visibleVideoResults
        : _videosSearchResult;

    // Artists section
    if (showArtists && _artistsSearchResult.isNotEmpty) {
      widgets.add(
        SectionTitle(
          context.l10n!.artists,
          primaryColor,
          icon: FluentIcons.person_24_filled,
        ),
      );

      final artists = _artistsSearchResult.take(3).toList();
      for (var index = 0; index < artists.length; index++) {
        final artist = Map<String, dynamic>.from(artists[index]);
        final artistId =
            artist['ytid']?.toString() ?? artist['title']?.toString() ?? '';
        if (artistId.isEmpty) continue;

        final borderRadius = getItemBorderRadius(index, artists.length);
        widgets.add(
          ArtistBar(
            key: listItemKey('search_artist', index, artist),
            artist: artist,
            borderRadius: borderRadius,
            onTap: () {
              context.push(
                '${NavigationManager.searchPath}/artist/${Uri.encodeComponent(artistId)}',
                extra: artist,
              );
            },
          ),
        );
      }
    }

    // Songs section
    if (showSongs && _songsSearchResult.isNotEmpty) {
      widgets.add(
        SectionTitle(
          context.l10n!.songs,
          primaryColor,
          icon: FluentIcons.music_note_1_24_filled,
        ),
      );

      final songsCount = _songsSearchResult.length > maxSongsInList
          ? maxSongsInList
          : _songsSearchResult.length;

      for (var index = 0; index < songsCount; index++) {
        final song = _songsSearchResult[index];
        final borderRadius = getItemBorderRadius(index, songsCount);
        widgets.add(
          SongBar(
            song,
            false,
            key: listItemKey('search_song', index, song),
            showMusicDuration: true,
            borderRadius: borderRadius,
            onPlay: () => _handleSearchSongPlay(song, index),
          ),
        );
      }
    }

    // Videos section
    if (showVideos && videoResults.isNotEmpty) {
      widgets.add(
        SectionTitle(
          _selectedTab == _SearchTab.videos && _videoSearchPerformed
              ? 'YouTube Videos'
              : 'Videos',
          primaryColor,
          icon: FluentIcons.video_24_filled,
        ),
      );

      final videosCount = videoResults.length > maxSongsInList
          ? maxSongsInList
          : videoResults.length;

      for (var index = 0; index < videosCount; index++) {
        final video = videoResults[index];
        if (video is! Map) continue;
        final borderRadius = getItemBorderRadius(index, videosCount);
        widgets.add(
          _SearchVideoBar(
            key: listItemKey('search_video', index, video),
            video: video,
            borderRadius: borderRadius,
            onTap: () => _handleSearchVideoPlay(videoResults, index),
          ),
        );
      }
    }

    // Albums section
    if (showPlaylists && _albumsSearchResult.isNotEmpty) {
      widgets.add(
        SectionTitle(
          context.l10n!.albums,
          primaryColor,
          icon: FluentIcons.album_24_filled,
        ),
      );

      final albumsCount = _albumsSearchResult.length > maxSongsInList
          ? maxSongsInList
          : _albumsSearchResult.length;

      for (var index = 0; index < albumsCount; index++) {
        final playlist = _albumsSearchResult[index];
        final borderRadius = getItemBorderRadius(index, albumsCount);

        widgets.add(
          PlaylistBar(
            key: listItemKey('search_album', index, playlist),
            playlist['title'],
            playlistId: playlist['ytid'],
            playlistArtwork: playlist['image'],
            cubeIcon: FluentIcons.cd_16_filled,
            isAlbum: true,
            borderRadius: borderRadius,
          ),
        );
      }
    }

    // Playlists section
    if (showPlaylists && _playlistsSearchResult.isNotEmpty) {
      widgets.add(
        SectionTitle(
          context.l10n!.playlists,
          primaryColor,
          icon: FluentIcons.text_bullet_list_24_filled,
        ),
      );

      final playlistsCount = _playlistsSearchResult.length > maxSongsInList
          ? maxSongsInList
          : _playlistsSearchResult.length;

      for (var index = 0; index < playlistsCount; index++) {
        final playlist = _playlistsSearchResult[index];
        final isLast = index == playlistsCount - 1;
        final borderRadius = getItemBorderRadius(index, playlistsCount);

        widgets.add(
          Padding(
            padding: isLast ? commonListViewBottomPadding : EdgeInsets.zero,
            child: PlaylistBar(
              key: listItemKey('search_playlist', index, playlist),
              playlist['title'],
              playlistId: playlist['ytid'],
              playlistArtwork: playlist['image'],
              cubeIcon: FluentIcons.apps_list_24_filled,
              borderRadius: borderRadius,
            ),
          ),
        );
      }
    }

    // Radio Stations section
    if (showRadio && _radioStationsSearchResult.isNotEmpty) {
      widgets.add(
        SectionTitle(
          context.l10n!.radioStations,
          primaryColor,
          icon: FluentIcons.speaker_2_24_filled,
        ),
      );

      final stationsCount = _radioStationsSearchResult.length > maxSongsInList
          ? maxSongsInList
          : _radioStationsSearchResult.length;

      for (var index = 0; index < stationsCount; index++) {
        final station = _radioStationsSearchResult[index];
        final isLast = index == stationsCount - 1;

        widgets.add(
          Padding(
            padding: isLast ? commonListViewBottomPadding : EdgeInsets.zero,
            child: RadioStationCard(
              key: listItemKey('search_radio_station', index, station),
              station: station,
              onPressed: () async {
                final success = await audioHandler.playRadioStream(
                  id: station.id,
                  name: station.name,
                  streamUrl: station.streamUrl,
                  image: station.image,
                  genre: station.genre,
                );
                if (!success && context.mounted) {
                  showToast(context, context.l10n!.failedPlayingRadio);
                }
              },
            ),
          ),
        );
      }
    }

    return Column(
      key: ValueKey(
        'results-${_selectedTab.name}-${_songsSearchResult.length}-'
        '${_videosSearchResult.length}-${_artistsSearchResult.length}-'
        '${_albumsSearchResult.length}-${_playlistsSearchResult.length}',
      ),
      children: widgets,
    );
  }

  List<dynamic> _prioritizeStudioTracks(List<dynamic> songs, String query) {
    final lowerQuery = query.toLowerCase();
    final isSearchingForLive =
        lowerQuery.contains('live') || lowerQuery.contains('concert');
    if (isSearchingForLive) return songs;

    final studioList = <dynamic>[];
    final liveList = <dynamic>[];

    for (final song in songs) {
      if (song is Map) {
        final title = (song['title'] ?? '').toString().toLowerCase();
        final isLiveOrUnofficial =
            title.contains('(live') ||
            title.contains('[live') ||
            title.contains('live at') ||
            title.contains('live from') ||
            title.contains('fancam') ||
            title.contains('concert');
        if (isLiveOrUnofficial) {
          liveList.add(song);
        } else {
          studioList.add(song);
        }
      } else {
        studioList.add(song);
      }
    }
    return [...studioList, ...liveList];
  }

  void _handleSearchSongPlay(dynamic song, int index) {
    if (song is! Map) return;
    final mode = searchQueueMode.value;
    if (mode == 'related_autoplay') {
      audioHandler.playSongWithRelated(song);
    } else if (mode == 'ask_every_time') {
      _showSearchQueueChoiceSheet(context, song, index);
    } else {
      // Default: 'search_results'
      final songsList = _songsSearchResult.whereType<Map>().toList();
      audioHandler.addPlaylistToQueue(
        songsList,
        replace: true,
        startIndex: index,
      );
    }
  }

  void _handleSearchVideoPlay(List<dynamic> source, int index) {
    final videos = source.whereType<Map>().toList();
    if (videos.isEmpty) return;
    final start = index < 0
        ? 0
        : index >= videos.length
        ? videos.length - 1
        : index;
    // Videos are ordinary queue entries; the player resolves their audio and
    // the Android motion layer shows the synced picture for the current track.
    // Open the player as well: a tapped video should be visible, not just
    // audible behind the mini player.
    unawaited(
      audioHandler.addPlaylistToQueue(videos, replace: true, startIndex: start),
    );
    // The root navigator hosts the full player above the tab shell; the tab's
    // own navigator would tuck it under the dock.
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(NowPlayingRoute(child: const MornyePlayerScreen()));
  }

  Future<void> _showSearchQueueChoiceSheet(
    BuildContext context,
    Map song,
    int index,
  ) {
    return GlassModalSheet.show<void>(
      context: context,
      detents: const {GlassSheetDetent.medium},
      settings: glassSheetSettings(context),
      builder: (sheetContext) {
        final labelColor = glassSheetLabelColor(sheetContext);
        final subtitleColor = glassSheetSubtitleColor(sheetContext);
        final isDark = GlassTheme.brightnessOf(sheetContext) == Brightness.dark;
        final rowColor = isDark
            ? CupertinoColors.white.withValues(alpha: 0.09)
            : CupertinoColors.black.withValues(alpha: 0.045);
        final selectedColor = isDark
            ? CupertinoColors.white.withValues(alpha: 0.14)
            : CupertinoColors.black.withValues(alpha: 0.08);

        Widget actionRow({
          required IconData icon,
          required String title,
          required String subtitle,
          required VoidCallback onTap,
        }) {
          return CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              decoration: BoxDecoration(
                color: rowColor,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: selectedColor,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(icon, size: 20, color: labelColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: labelColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.25,
                            color: subtitleColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    CupertinoIcons.chevron_right,
                    size: 15,
                    color: subtitleColor,
                  ),
                ],
              ),
            ),
          );
        }

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  song['title']?.toString() ?? 'Play Song',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: labelColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  song['artist']?.toString() ?? '',
                  style: TextStyle(fontSize: 14, color: subtitleColor),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 20),
                actionRow(
                  icon: CupertinoIcons.list_bullet,
                  title: 'Play with Search Queue',
                  subtitle: 'Keep the whole result list lined up next',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    final songsList = _songsSearchResult
                        .whereType<Map>()
                        .toList();
                    audioHandler.addPlaylistToQueue(
                      songsList,
                      replace: true,
                      startIndex: index,
                    );
                  },
                ),
                const SizedBox(height: 10),
                actionRow(
                  icon: CupertinoIcons.radiowaves_right,
                  title: 'Play with Related Songs',
                  subtitle: 'Let the algorithm do its little dance',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    audioHandler.playSongWithRelated(song);
                  },
                ),
                const SizedBox(height: 10),
                actionRow(
                  icon: FluentIcons.video_24_regular,
                  title: 'Convert to Video',
                  subtitle: 'Find and play the official music video',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    convertSongToVideo(
                      sheetContext,
                      song,
                      song['ytid']?.toString() ?? '',
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SearchResultsHeader extends StatelessWidget {
  const _SearchResultsHeader({
    required this.query,
    required this.fetching,
    required this.onBack,
  });

  final String query;
  final ValueNotifier<bool> fetching;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final subColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.6)
        : const Color(0xFF8E8E93);

    return Row(
      children: [
        GlassIconButton(
          icon: Icon(CupertinoIcons.back, color: titleColor),
          onPressed: onBack,
          size: 42,
          iconSize: 19,
          semanticLabel: 'Back to Explore',
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Search results',
                style: TextStyle(fontSize: 12, color: subColor),
              ),
              Text(
                query,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.4,
                  color: titleColor,
                ),
              ),
            ],
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: fetching,
          builder: (context, loading, _) => AnimatedOpacity(
            opacity: loading ? 1 : 0,
            duration: const Duration(milliseconds: 150),
            child: const CupertinoTheme(
              data: CupertinoThemeData(brightness: Brightness.dark),
              child: CupertinoActivityIndicator(radius: 9),
            ),
          ),
        ),
      ],
    );
  }
}

/// A wide 16:9 video row: thumbnail with a duration badge, then title and
/// channel. Tapping queues the clip so the player's motion layer can show its
/// picture synced to the audio.
class _SearchVideoBar extends StatelessWidget {
  const _SearchVideoBar({
    required this.video,
    required this.borderRadius,
    required this.onTap,
    super.key,
  });

  final Map video;
  final BorderRadius borderRadius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final subColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.62)
        : const Color(0xFF8E8E93);
    final thumbnail =
        [video['image'], video['highResImage'], video['lowResImage']]
            .map((value) => value?.toString() ?? '')
            .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    final duration = video['duration'];
    final title = (video['title'] ?? '').toString().trim();
    final artist = (video['artist'] ?? video['videoAuthor'] ?? '')
        .toString()
        .trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Material(
          color: isDark
              ? CupertinoColors.white.withValues(alpha: 0.07)
              : CupertinoColors.white.withValues(alpha: 0.72),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 132,
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (thumbnail.isNotEmpty)
                              CachedNetworkImage(
                                imageUrl: thumbnail,
                                fit: BoxFit.cover,
                                placeholder: (_, __) =>
                                    const ColoredBox(color: Color(0xFF1C1C1E)),
                                errorWidget: (_, __, ___) => const ColoredBox(
                                  color: Color(0xFF1C1C1E),
                                  child: Icon(
                                    FluentIcons.video_24_regular,
                                    color: CupertinoColors.systemGrey,
                                    size: 24,
                                  ),
                                ),
                              )
                            else
                              const ColoredBox(
                                color: Color(0xFF1C1C1E),
                                child: Icon(
                                  FluentIcons.video_24_regular,
                                  color: CupertinoColors.systemGrey,
                                  size: 24,
                                ),
                              ),
                            if (duration is int && duration > 0)
                              Positioned(
                                right: 4,
                                bottom: 4,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.shadow
                                        .withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      formatDuration(duration),
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Center(
                              child: Icon(
                                FluentIcons.play_circle_24_filled,
                                color: Theme.of(context).colorScheme.onSurface
                                    .withValues(alpha: 0.92),
                                size: 28,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: titleColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                        ),
                        if (artist.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: subColor, fontSize: 12),
                          ),
                        ],
                      ],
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
}

class _SearchResultsEmpty extends StatelessWidget {
  const _SearchResultsEmpty({
    required this.query,
    required this.fetching,
    this.scope,
  });

  final String query;
  final ValueNotifier<bool> fetching;

  /// The selected category, e.g. "videos"; null for the All tab.
  final String? scope;

  @override
  Widget build(BuildContext context) {
    final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? CupertinoColors.white : const Color(0xFF1C1C1E);
    final subColor = isDark
        ? CupertinoColors.white.withValues(alpha: 0.6)
        : const Color(0xFF8E8E93);

    return ValueListenableBuilder<bool>(
      valueListenable: fetching,
      builder: (context, loading, _) {
        if (loading) {
          return const Padding(
            padding: EdgeInsets.only(top: 80),
            child: Center(
              child: CupertinoTheme(
                data: CupertinoThemeData(brightness: Brightness.dark),
                child: CupertinoActivityIndicator(radius: 16),
              ),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 70, 24, 20),
          child: Column(
            children: [
              Icon(FluentIcons.search_24_regular, size: 44, color: subColor),
              const SizedBox(height: 14),
              Text(
                scope == null
                    ? 'No results for “$query”'
                    : 'No $scope for “$query”',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: titleColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Try the dock search with a different spelling, artist or album.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.35, color: subColor),
              ),
            ],
          ),
        );
      },
    );
  }
}
