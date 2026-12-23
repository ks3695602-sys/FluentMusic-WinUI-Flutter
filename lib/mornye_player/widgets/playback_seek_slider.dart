import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:musify/mornye_player/theme/mornye_theme.dart';
import 'package:musify/mornye_player/utils/playback_seek_preview.dart';
import 'package:musify/mornye_player/widgets/expressive_seek_track.dart';
import 'package:musify/mornye_player/widgets/mornye_player_slider.dart';

/// Previews scrubbing locally and seeks once when the gesture ends.
class PlaybackSeekSlider extends StatefulWidget {
  final Duration position;
  final Duration duration;
  final Future<void> Function(Duration) onSeek;
  final PlaybackSeekPreview? preview;
  final bool playing;

  /// Mornye only: a hairline track with no side inset, for the desktop
  /// player capsule.
  final bool hairline;

  /// The track reaches both ends of the slider instead of leaving room for
  /// the thumb, to line up with the artwork above it.
  final bool edgeAligned;

  const PlaybackSeekSlider({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.preview,
    this.playing = false,
    this.hairline = false,
    this.edgeAligned = false,
  });

  @override
  State<PlaybackSeekSlider> createState() => _PlaybackSeekSliderState();
}

class _PlaybackSeekSliderState extends State<PlaybackSeekSlider> {
  double? _previewMs;

  /// The thumb stays on the committed target until the engine reports near
  /// it; without this the old position tick snapped it back for a frame.
  double? _heldMs;
  Timer? _holdTimer;
  static const Duration _holdTimeout = Duration(seconds: 2);
  static const int _holdToleranceMs = 1200;

  int _gestureGeneration = 0;
  Object? _previewSession;

  void _start(double value) {
    _gestureGeneration++;
    _holdTimer?.cancel();
    _holdTimer = null;
    _heldMs = null;
    _previewMs = value;
    _previewSession = widget.preview?.begin(
      Duration(milliseconds: value.round()),
    );
  }

  void _preview(double value) {
    setState(() => _previewMs = value);
    final session = _previewSession;
    if (session != null) {
      widget.preview?.update(session, Duration(milliseconds: value.round()));
    }
  }

  Future<void> _adjust(double value) {
    _start(value);
    _preview(value);
    return _commit(value);
  }

  Future<void> _commit(double value) async {
    final generation = _gestureGeneration;
    final preview = widget.preview;
    final session = _previewSession;
    final maxMs = widget.duration.inMilliseconds.toDouble();
    final target = maxMs > 0 ? value.clamp(0, maxMs).toDouble() : value;

    _holdTimer?.cancel();
    _holdTimer = null;
    _heldMs = target;
    if (mounted) {
      setState(() => _previewMs = null);
    } else {
      _previewMs = null;
    }

    try {
      await widget.onSeek(Duration(milliseconds: target.round()));
    } finally {
      preview?.end(session);
      // A seek that never lands must not pin the thumb forever.
      if (mounted && generation == _gestureGeneration && _heldMs == target) {
        _holdTimer?.cancel();
        _holdTimer = Timer(_holdTimeout, () {
          if (mounted) setState(() => _heldMs = null);
        });
      }
    }
  }

  @override
  void didUpdateWidget(PlaybackSeekSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    final held = _heldMs;
    if (held == null) return;
    final reported = widget.position.inMilliseconds.toDouble();
    if ((reported - held).abs() <= _holdToleranceMs) {
      _holdTimer?.cancel();
      _holdTimer = null;
      _heldMs = null; // build follows this callback, so no setState needed
    }
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    final preview = widget.preview;
    final session = _previewSession;
    // Rotation or track replacement can remove this slider during layout.
    // Notify surviving lyrics/time labels after that frame has finished.
    WidgetsBinding.instance.addPostFrameCallback((_) => preview?.end(session));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.duration.inMilliseconds;
    final enabled = durationMs > 0;
    final maxMs = enabled ? durationMs.toDouble() : 1.0;
    if (context.isMornye) {
      final currentMs =
          (_previewMs ?? _heldMs ?? widget.position.inMilliseconds)
              .clamp(0, maxMs)
              .toDouble();
      String percentage(double milliseconds) =>
          '${(milliseconds / maxMs * 100).clamp(0, 100).round()}%';
      return Semantics(
        slider: true,
        enabled: enabled,
        excludeSemantics: true,
        value: percentage(currentMs),
        increasedValue: enabled
            ? percentage((currentMs + 5000).clamp(0, maxMs).toDouble())
            : null,
        decreasedValue: enabled
            ? percentage((currentMs - 5000).clamp(0, maxMs).toDouble())
            : null,
        onIncrease: enabled
            ? () => _adjust((currentMs + 5000).clamp(0, maxMs).toDouble())
            : null,
        onDecrease: enabled
            ? () => _adjust((currentMs - 5000).clamp(0, maxMs).toDouble())
            : null,
        child: IgnorePointer(
          ignoring: !enabled,
          child: MornyePlayerSlider(
            activeColor:
                SliderTheme.of(context).activeTrackColor ?? Colors.white,
            inactiveColor:
                SliderTheme.of(context).inactiveTrackColor ?? Colors.white12,
            value: enabled ? currentMs : 0,
            max: maxMs,
            trackHeight: widget.hairline ? 2 : 6,
            height: widget.hairline ? 10 : 44,
            inset: widget.hairline || widget.edgeAligned
                ? 0
                : MornyePlayerSlider.horizontalInset,
            onChangeStart: _start,
            onChanged: _preview,
            onChangeEnd: _commit,
          ),
        ),
      );
    }
    return ExpressiveSeekTrack(
      playing:
          widget.playing &&
          enabled &&
          widget.position < widget.duration &&
          _previewMs == null,
      child: Slider(
        value: enabled
            ? (_previewMs ??
                      _heldMs ??
                      widget.position.inMilliseconds.toDouble())
                  .clamp(0, maxMs)
            : 0,
        max: maxMs,
        // Keeps the default 48dp height around the 20dp thumb.
        padding: widget.edgeAligned
            ? const EdgeInsets.symmetric(vertical: 14)
            : null,
        onChangeStart: enabled ? _start : null,
        onChanged: enabled ? _preview : null,
        onChangeEnd: enabled ? _commit : null,
      ),
    );
  }
}
