import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

/// Updates time labels at media-second boundaries between engine reports.
///
/// The audio engine reports its position roughly once a second. Recomputing the
/// label only from those reports leaves it frozen between ticks, so while
/// playing this widget anchors on the newest report and advances the label
/// locally with a wall clock (honouring [PlaybackState.speed]).
class PlaybackTimeBuilder extends StatefulWidget {
  const PlaybackTimeBuilder({
    super.key,
    required this.position,
    required this.duration,
    required this.playback,
    required this.builder,
    this.preview,
  });

  final Duration position;
  final Duration duration;
  final PlaybackState? playback;
  final Duration? preview;
  final Widget Function(BuildContext context, int seconds) builder;

  @override
  State<PlaybackTimeBuilder> createState() => _PlaybackTimeBuilderState();
}

class _PlaybackTimeBuilderState extends State<PlaybackTimeBuilder>
    with WidgetsBindingObserver {
  Timer? _timer;
  int _seconds = 0;
  bool _visible = false;
  bool _foreground = true;

  DateTime? _anchorWall;
  Duration _anchorPosition = Duration.zero;
  bool _anchored = false;

  bool _playing(PlaybackState? state) =>
      state != null &&
      state.playing &&
      state.processingState == AudioProcessingState.ready;

  bool _validSpeed(double speed) => speed.isFinite && speed > 0;

  Duration _clamp(Duration position) {
    var value = position;
    if (value < Duration.zero) value = Duration.zero;
    if (widget.duration > Duration.zero && value > widget.duration) {
      value = widget.duration;
    }
    return value;
  }

  /// The freshest engine position. `widget.position` now comes from the live
  /// position stream; [PlaybackState.updatePosition] only changes when an
  /// event is published, so it is the fallback, not the preference.
  Duration _enginePosition() => _clamp(widget.position);

  /// The position to display right now: preview, engine, or local interpolation.
  Duration _effectivePosition() {
    final preview = widget.preview;
    if (preview != null) return _clamp(preview);

    final playback = widget.playback;
    final speed = playback?.speed ?? 1.0;
    if (!_anchored || !_playing(playback) || !_validSpeed(speed)) {
      return _enginePosition();
    }

    final wall = _anchorWall;
    if (wall == null) return _anchorPosition;
    final elapsed = DateTime.now().difference(wall);
    if (elapsed <= Duration.zero) return _anchorPosition;

    return _clamp(
      _anchorPosition +
          Duration(microseconds: (elapsed.inMicroseconds * speed).round()),
    );
  }

  void _anchor(Duration position) {
    _anchorWall = DateTime.now();
    _anchorPosition = _clamp(position);
    _anchored = true;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
  }

  bool _isForeground(AppLifecycleState? state) =>
      state != AppLifecycleState.paused &&
      state != AppLifecycleState.hidden &&
      state != AppLifecycleState.detached;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(PlaybackTimeBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = _isForeground(state);
    if (!mounted) return;
    setState(_sync);
  }

  /// Takes one engine report and either anchors on it or keeps the current
  /// local interpolation. Only called outside the timer tick.
  void _sync() {
    _timer?.cancel();
    _timer = null;

    final preview = widget.preview;
    if (preview != null) {
      _anchored = false;
      _anchorWall = null;
      _seconds = _clamp(preview).inSeconds;
      return;
    }

    final playback = widget.playback;
    final speed = playback?.speed ?? 1.0;
    if (!_playing(playback) || !_validSpeed(speed)) {
      _anchored = false;
      _anchorWall = null;
      _seconds = _enginePosition().inSeconds;
      return;
    }

    final report = _enginePosition();
    var anchor = report;
    if (_anchored) {
      final shown = _effectivePosition();
      final backwards = shown - report;
      // Engine reports can lag the wall clock by a fraction of a second. Keep
      // the label monotonic for that jitter, but accept real (large) seeks.
      if (backwards > Duration.zero &&
          backwards < const Duration(milliseconds: 1500)) {
        anchor = shown;
      }
    }

    _anchor(anchor);
    _seconds = _effectivePosition().inSeconds;
    _schedule(playback!);
  }

  bool _canTick(PlaybackState playback, Duration position) {
    return _visible &&
        _foreground &&
        widget.preview == null &&
        _playing(playback) &&
        _validSpeed(playback.speed) &&
        (widget.duration <= Duration.zero || position < widget.duration);
  }

  void _schedule(PlaybackState playback) {
    final position = _effectivePosition();
    if (!_canTick(playback, position)) return;

    final withinSecond =
        position.inMicroseconds % Duration.microsecondsPerSecond;
    final remaining = Duration.microsecondsPerSecond - withinSecond;
    final delay = (remaining / playback.speed).ceil().clamp(1000, 1000000);
    _timer = Timer(Duration(microseconds: delay), _onTick);
  }

  void _onTick() {
    if (!mounted) return;
    final playback = widget.playback;
    if (playback == null) return;

    final position = _effectivePosition();
    if (!_canTick(playback, position)) {
      _timer = null;
      return;
    }

    final seconds = position.inSeconds;
    if (seconds != _seconds) {
      setState(() => _seconds = seconds);
    }
    _schedule(playback);
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _seconds);
}
