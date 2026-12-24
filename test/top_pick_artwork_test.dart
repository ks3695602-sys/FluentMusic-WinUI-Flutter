import 'package:flutter_test/flutter_test.dart';
import 'package:musify/widgets/top_picks/top_pick_artwork.dart';

void main() {
  group('topPickArtworkUrl', () {
    test('upgrades YouTube thumbnails and keeps the query string', () {
      final media = {
        'image': 'https://i.ytimg.com/vi/abc123/hqdefault.jpg?sqp=xyz&rs=abcd',
      };
      expect(
        topPickArtworkUrl(media),
        'https://i.ytimg.com/vi/abc123/maxresdefault.jpg?sqp=xyz&rs=abcd',
      );
    });

    test('upgrades Google user content thumbnails to a large size', () {
      final media = {
        'highResImage':
            'https://lh3.googleusercontent.com/cover=w60-h60-l90-rj',
      };
      expect(
        topPickArtworkUrl(media),
        'https://lh3.googleusercontent.com/cover=w1080-h1080-l90-rj',
      );
    });

    test('skips an empty high resolution field and uses the next image', () {
      final media = {
        'highResImage': '',
        'image': 'https://i.ytimg.com/vi/abc123/default.jpg',
      };
      expect(
        topPickArtworkUrl(media),
        'https://i.ytimg.com/vi/abc123/maxresdefault.jpg',
      );
    });

    test('returns null when no artwork is present', () {
      expect(topPickArtworkUrl({'title': 'No cover'}), isNull);
    });
  });

  group('topPickArtworkQuality', () {
    test('treats an upgradeable low-res source as high quality', () {
      expect(
        topPickArtworkQuality({
          'highResImage':
              'https://lh3.googleusercontent.com/cover=w60-h60-l90-rj',
        }),
        TopPickArtworkQuality.high,
      );
      expect(
        topPickArtworkQuality({
          'image': 'https://i.ytimg.com/vi/abc123/default.jpg',
        }),
        TopPickArtworkQuality.high,
      );
    });

    test('still marks unupgradeable small images as low quality', () {
      expect(
        topPickArtworkQuality({
          'image': 'https://cdn.example.com/cover=w120-h120.jpg',
        }),
        TopPickArtworkQuality.low,
      );
    });

    test('treats local files as usable artwork', () {
      expect(
        topPickArtworkQuality({'highResImage': '/storage/cover.jpg'}),
        TopPickArtworkQuality.high,
      );
    });

    test('marks missing artwork as low quality', () {
      expect(
        topPickArtworkQuality({'title': 'No cover'}),
        TopPickArtworkQuality.low,
      );
    });
  });
}
