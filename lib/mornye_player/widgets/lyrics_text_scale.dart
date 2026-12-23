import 'package:material_ui/material_ui.dart';
import 'package:musify/services/lyrics/lyrics_font_size.dart';
import 'package:musify/services/settings_manager.dart' show lyricsFontSize;

/// Applies the lyric size preference on top of the system's accessibility
/// scaling. The Mornye lyric baseline is the 28 px default, so the factor is
/// the chosen size divided by 28.
class LyricsTextScale extends StatelessWidget {
  const LyricsTextScale({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: lyricsFontSize,
      builder: (context, size, _) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: LyricsTextScaler(
              media.textScaler,
              lyricsFontSizeScale(size),
            ),
          ),
          child: child,
        );
      },
      child: child,
    );
  }
}

class LyricsTextScaler extends TextScaler {
  const LyricsTextScaler(this.system, this.factor);
  final TextScaler system;
  final double factor;

  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is LyricsTextScaler &&
      other.system == system &&
      other.factor == factor;

  @override
  int get hashCode => Object.hash(system, factor);
}
