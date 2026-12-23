import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/mornye_player/controllers/player_metadata_controller.dart';
import 'package:musify/mornye_player/l10n/l10n.dart';
import 'package:musify/mornye_player/providers/settings_provider.dart';
import 'package:musify/mornye_player/providers/song_lyrics_offset_provider.dart';
import 'package:musify/mornye_player/widgets/audio_info_sheet.dart';
import 'package:musify/mornye_player/widgets/playback_tempo_sheet.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/lyrics/lyrics_settings.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/glass/glass_sheet_style.dart';
import 'package:musify/widgets/song_glass_menu.dart';

/// Formats a lyric offset for display, keeping the sign explicit.
String formatLyricsOffsetMs(int offsetMs) =>
    offsetMs > 0 ? '+$offsetMs ms' : '$offsetMs ms';

/// The player's expanded overflow menu: the shared song actions plus the
/// playback, lyric-timing and artwork controls that only make sense here.
class PlayerOverflowMenu extends ConsumerStatefulWidget {
  const PlayerOverflowMenu({
    required this.mediaItem,
    required this.metadata,
    required this.colorScheme,
    required this.actionSize,
    required this.showSongArtwork,
    required this.onToggleSongArtwork,
    required this.videoUnavailableReason,
    super.key,
  });

  final MediaItem mediaItem;
  final PlayerMetadataController metadata;
  final ColorScheme colorScheme;
  final double actionSize;
  final bool showSongArtwork;
  final VoidCallback onToggleSongArtwork;

  /// Why the video/song artwork switch is unavailable, or null when it works.
  final String? videoUnavailableReason;

  @override
  ConsumerState<PlayerOverflowMenu> createState() => _PlayerOverflowMenuState();
}

class _PlayerOverflowMenuState extends ConsumerState<PlayerOverflowMenu> {
  final ValueNotifier<bool> _songDownloadStatus = ValueNotifier(false);
  late final ValueNotifier<bool> _songLikeStatus;
  late final ValueNotifier<bool> _songOfflineStatus;
  late String _ytid;

  @override
  void initState() {
    super.initState();
    _ytid = _ytidOf(widget.mediaItem);
    _songLikeStatus = ValueNotifier(isSongAlreadyLiked(_ytid));
    _songOfflineStatus = ValueNotifier(isSongAlreadyOffline(_ytid));
    userLikedSongsList.addListener(_syncLikeStatus);
    userOfflineSongs.addListener(_syncOfflineStatus);
  }

  @override
  void didUpdateWidget(covariant PlayerOverflowMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ytid = _ytidOf(widget.mediaItem);
    if (ytid != _ytid) {
      _ytid = ytid;
      _songLikeStatus.value = isSongAlreadyLiked(_ytid);
      _songOfflineStatus.value = isSongAlreadyOffline(_ytid);
    }
  }

  @override
  void dispose() {
    userLikedSongsList.removeListener(_syncLikeStatus);
    userOfflineSongs.removeListener(_syncOfflineStatus);
    _songLikeStatus.dispose();
    _songOfflineStatus.dispose();
    _songDownloadStatus.dispose();
    super.dispose();
  }

  static String _ytidOf(MediaItem item) =>
      item.extras?['ytid']?.toString() ?? '';

  void _syncLikeStatus() {
    final liked = isSongAlreadyLiked(_ytid);
    if (_songLikeStatus.value != liked) _songLikeStatus.value = liked;
  }

  void _syncOfflineStatus() {
    final offline = isSongAlreadyOffline(_ytid);
    if (_songOfflineStatus.value != offline) _songOfflineStatus.value = offline;
  }

  void _selectLyricsProvider(LyricsProvider provider) {
    setPreferredLyricsProvider(provider);
    unawaited(widget.metadata.reloadLyrics());
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final songKey = songLyricsOffsetKeyOf(widget.mediaItem);
    final songOffset = ref.watch(songLyricsOffsetMsProvider(songKey));
    final appOffset = ref.watch(appLyricsOffsetProvider);
    final song = mediaItemToMap(widget.mediaItem);
    final moreTooltip = MaterialLocalizations.of(context).moreButtonTooltip;
    final preferredProvider = preferredLyricsProvider();
    final sharedItems = buildSongGlassMenuItems(
      context: context,
      song: song,
      ytid: _ytid,
      songLikeStatus: _songLikeStatus,
      songOfflineStatus: _songOfflineStatus,
      songDownloadStatus: _songDownloadStatus,
      showQueueActions: true,
      showGoToArtist: true,
      showConvertToVideo: false,
    );

    return SizedBox.square(
      dimension: 48,
      child: DarkGlassMenuTheme(
        child: ValueListenableBuilder<String>(
          valueListenable: liquidGlassQualitySetting,
          builder: (context, qualityName, _) => GlassMenu(
            semanticLabel: moreTooltip,
            quality: parseGlassQuality(qualityName),
            // The trigger stays a plain control on the player surface; only
            // the open menu is glass.
            menuWidth: 268,
            menuPadding: const EdgeInsets.all(8),
            itemBorderRadius: 18,
            maxStackHeight: MediaQuery.sizeOf(context).height * 0.62,
            settings: glassSheetSettings(context, brightness: Brightness.dark),
            triggerBuilder: (menuContext, toggle) => IconButton(
              tooltip: MaterialLocalizations.of(menuContext).moreButtonTooltip,
              color: widget.colorScheme.onSurface,
              iconSize: widget.actionSize,
              icon: const Icon(CupertinoIcons.ellipsis),
              onPressed: toggle,
            ),
            items: [
              ...sharedItems,
              const GlassMenuDivider(),
              GlassMenuItem(
                title: context.l10n.audioInfoTitle,
                icon: const Icon(CupertinoIcons.info_circle),
                onTap: () => unawaited(
                  showAudioInfoSheet(context, metadata: widget.metadata),
                ),
              ),
              GlassMenuItem(
                title: context.l10n.playbackTempoTitle,
                subtitle: playbackTempoSettingsSummary(context.l10n, settings),
                icon: const Icon(CupertinoIcons.speedometer),
                onTap: () => unawaited(showPlaybackTempoSheet(context)),
              ),
              GlassMenuItem(
                title: context.l10n.nowPlayingVolume,
                icon: const Icon(CupertinoIcons.volume_up),
                isSelected: settings.playerShowVolume,
                onTap: () => ref
                    .read(settingsProvider.notifier)
                    .setPlayerShowVolume(!settings.playerShowVolume),
              ),
              const GlassMenuDivider(),
              GlassMenuItem(
                title: 'Lyrics source',
                subtitle: preferredProvider?.displayName ?? 'Fallback',
                icon: const Icon(CupertinoIcons.text_alignleft),
                submenu: [
                  for (final provider in lyricsProviderOrder.value)
                    GlassMenuItem(
                      title: provider.displayName,
                      semanticsSelected: preferredProvider == provider,
                      trailing: preferredProvider == provider
                          ? const Icon(CupertinoIcons.checkmark_alt, size: 18)
                          : null,
                      onTap: () => _selectLyricsProvider(provider),
                    ),
                ],
                onTap: () {},
              ),
              GlassMenuItem(
                title: 'Lyrics offset',
                subtitle: formatLyricsOffsetMs(appOffset + songOffset),
                icon: const Icon(CupertinoIcons.time),
                submenu: [LyricsOffsetEditor(songKey: songKey)],
                onTap: () {},
              ),
              GlassMenuItem(
                title: widget.showSongArtwork
                    ? 'Show video artwork'
                    : 'Show song artwork',
                subtitle: widget.videoUnavailableReason,
                icon: Icon(
                  widget.showSongArtwork
                      ? CupertinoIcons.play_rectangle
                      : CupertinoIcons.photo,
                ),
                enabled: widget.videoUnavailableReason == null,
                onTap: widget.onToggleSongArtwork,
              ),
              if (!offlineMode.value) ...[
                const GlassMenuDivider(),
                GlassMenuItem(
                  title: 'Convert to Video',
                  icon: const Icon(CupertinoIcons.play_rectangle),
                  onTap: () => unawaited(
                    convertSongToVideo(context, song, _ytid, openPlayer: false),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact offset editor shown inside the player menu: one row for the current
/// song, one for the app-wide default.
class LyricsOffsetEditor extends ConsumerWidget implements PreferredSizeWidget {
  const LyricsOffsetEditor({required this.songKey, super.key});

  final String songKey;

  @override
  Size get preferredSize => const Size.fromHeight(172);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songOffset = ref.watch(songLyricsOffsetMsProvider(songKey));
    final appOffset = ref.watch(appLyricsOffsetProvider);
    final offsets = ref.read(songLyricsOffsetsProvider.notifier);
    final appOffsets = ref.read(appLyricsOffsetProvider.notifier);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _OffsetSection(
            label: 'This song',
            valueMs: songOffset,
            onDelta: (delta) => offsets.setOffset(songKey, songOffset + delta),
            onReset: () => offsets.reset(songKey),
          ),
          const GlassMenuDivider(height: 8),
          _OffsetSection(
            label: 'All songs',
            valueMs: appOffset,
            onDelta: (delta) => appOffsets.setOffset(appOffset + delta),
            onReset: appOffsets.reset,
          ),
        ],
      ),
    );
  }
}

class _OffsetSection extends StatelessWidget {
  const _OffsetSection({
    required this.label,
    required this.valueMs,
    required this.onDelta,
    required this.onReset,
  });

  final String label;
  final int valueMs;
  final ValueChanged<int> onDelta;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.68),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                formatLyricsOffsetMs(valueMs),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _OffsetStepButton(label: '-50', onTap: () => onDelta(-50)),
              const SizedBox(width: 6),
              _OffsetStepButton(label: 'Reset', onTap: onReset),
              const SizedBox(width: 6),
              _OffsetStepButton(label: '+50', onTap: () => onDelta(50)),
            ],
          ),
        ],
      ),
    );
  }
}

class _OffsetStepButton extends StatelessWidget {
  const _OffsetStepButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: SizedBox(
        height: 34,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          borderRadius: BorderRadius.circular(10),
          color: Colors.white.withValues(alpha: 0.12),
          onPressed: onTap,
          child: Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
