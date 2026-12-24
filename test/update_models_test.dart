import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/updates/update_models.dart';

UpdateRelease _release({
  required String tag,
  List<UpdateAsset> assets = const [],
  bool prerelease = false,
  bool draft = false,
  DateTime? publishedAt,
}) {
  return UpdateRelease(
    tagName: tag,
    version: cleanVersion(tag),
    title: tag,
    notes: '',
    pageUrl:
        'https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/tag/$tag',
    publishedAt: publishedAt,
    assets: assets,
    prerelease: prerelease,
    draft: draft,
  );
}

UpdateAsset _asset(String name) {
  return UpdateAsset(
    name: name,
    downloadUrl: 'https://example.com/$name',
    sizeBytes: 1024,
  );
}

void main() {
  group('compareVersions', () {
    test('compares numeric versions', () {
      expect(compareVersions('1.5.7', '1.5.6'), greaterThan(0));
      expect(compareVersions('1.5.7', '1.5.7'), 0);
      expect(compareVersions('v1.4.9', '1.5.0'), lessThan(0));
    });

    test('a release is newer than a prerelease with the same core', () {
      expect(compareVersions('1.5.7', '1.5.7-beta.1'), greaterThan(0));
      expect(compareVersions('1.5.7-beta.1', '1.5.7'), lessThan(0));
    });
  });

  group('UpdateRelease parsing', () {
    test('reads prerelease, draft, and assets from GitHub JSON', () {
      final release = UpdateRelease.fromJson({
        'tag_name': 'win-v0.5.0',
        'name': 'FluentMusic for Windows 0.5.0',
        'body': 'notes',
        'html_url': 'https://example.com/release',
        'published_at': '2026-12-22T12:17:11Z',
        'prerelease': true,
        'draft': false,
        'assets': [
          {
            'name': 'FluentMusic-0.5.0.0-win-x64-portable.zip',
            'browser_download_url': 'https://example.com/win.zip',
            'size': 12345,
          },
        ],
      });

      expect(release.version, 'win-v0.5.0');
      expect(release.prerelease, isTrue);
      expect(release.draft, isFalse);
      expect(release.assets, hasLength(1));
      expect(release.assets.first.sizeBytes, 12345);
    });

    test('keeps assets when rehydrating Hive-style maps from cache', () {
      final cached = <dynamic, dynamic>{
        'tag_name': 'v1.5.8',
        'name': 'FluentMusic v1.5.8',
        'body': 'notes',
        'html_url': 'https://example.com/release',
        'published_at': '2026-12-24T11:43:44Z',
        'prerelease': false,
        'draft': false,
        'assets': [
          <dynamic, dynamic>{
            'name': 'FluentMusic-universal-release.apk',
            'browser_download_url':
                'https://example.com/FluentMusic-universal-release.apk',
            'size': 58785541,
            'digest': 'sha256:abc',
          },
        ],
      };

      final release = UpdateRelease.fromJson(Map<String, dynamic>.from(cached));

      expect(release.assets, hasLength(1));
      expect(release.assets.single.sizeBytes, 58785541);
      expect(release.assets.single.digest, 'sha256:abc');
      expect(
        selectAsset(release, android: true, windows: false)?.downloadUrl,
        'https://example.com/FluentMusic-universal-release.apk',
      );
    });
  });

  group('selectAsset', () {
    test('prefers universal APK then arm64 APK on Android', () {
      final release = _release(
        tag: 'v1.5.7',
        assets: [
          _asset('FluentMusic-windows-x64.zip'),
          _asset('FluentMusic-arm64-release.apk'),
          _asset('FluentMusic-universal-release.apk'),
        ],
      );

      final androidAsset = selectAsset(release, android: true, windows: false);
      expect(androidAsset?.name, 'FluentMusic-universal-release.apk');
    });

    test('never returns a Windows asset when Android has no APK', () {
      final release = _release(
        tag: 'win-v0.5.0',
        assets: [
          _asset('FluentMusic-0.5.0.0-win-x64-portable.zip'),
          _asset('FluentMusic-0.5.0.0-win-x64-setup.exe'),
        ],
      );

      expect(selectAsset(release, android: true, windows: false), isNull);
    });

    test('picks the Windows x64 zip on Windows', () {
      final release = _release(
        tag: 'v1.5.7',
        assets: [
          _asset('FluentMusic-universal-release.apk'),
          _asset('FluentMusic-windows-x64.zip'),
        ],
      );

      final windowsAsset = selectAsset(release, android: false, windows: true);
      expect(windowsAsset?.name, 'FluentMusic-windows-x64.zip');
    });

    test('downloadUrl falls back to the release page when no asset fits', () {
      final release = _release(tag: 'v1.5.8', assets: const []);
      final result = UpdateCheckResult(
        currentVersion: '1.5.7',
        release: release,
        checkedAt: DateTime.utc(2026, 12, 23),
        updateAvailable: true,
      );

      expect(result.preferredAsset, isNull);
      expect(result.downloadUrl, release.pageUrl);
    });

    test('picks a Windows portable zip with win-x64 in its name', () {
      final release = _release(
        tag: 'win-v0.5.0',
        assets: [
          _asset('FluentMusic-0.5.0.0-win-x64-portable.zip'),
          _asset('FluentMusic-0.5.0.0-win-x64-setup.exe'),
        ],
      );

      expect(
        selectAsset(release, android: false, windows: true)?.name,
        'FluentMusic-0.5.0.0-win-x64-portable.zip',
      );
    });
  });

  group('isReleaseEligible', () {
    test('rejects prereleases and drafts', () {
      final prerelease = _release(
        tag: 'v1.6.0',
        prerelease: true,
        assets: [_asset('FluentMusic-universal-release.apk')],
      );
      final draft = _release(
        tag: 'v1.6.0',
        draft: true,
        assets: [_asset('FluentMusic-universal-release.apk')],
      );

      expect(
        isReleaseEligible(prerelease, android: true, windows: false),
        isFalse,
      );
      expect(isReleaseEligible(draft, android: true, windows: false), isFalse);
    });

    test('rejects Windows-only tags and Windows-only assets on Android', () {
      final windowsTag = _release(
        tag: 'win-v0.5.0',
        assets: [_asset('FluentMusic-0.5.0.0-win-x64-portable.zip')],
      );
      final windowsAsset = _release(
        tag: 'v1.5.8',
        assets: [_asset('FluentMusic-windows-x64.zip')],
      );

      expect(
        isReleaseEligible(windowsTag, android: true, windows: false),
        isFalse,
      );
      expect(
        isReleaseEligible(windowsAsset, android: true, windows: false),
        isFalse,
      );
    });

    test('accepts a stable combined release with an APK', () {
      final release = _release(
        tag: 'v1.5.7',
        assets: [
          _asset('FluentMusic-universal-release.apk'),
          _asset('FluentMusic-windows-x64.zip'),
        ],
      );

      expect(isReleaseEligible(release, android: true, windows: false), isTrue);
      expect(isReleaseEligible(release, android: false, windows: true), isTrue);
    });
  });
}
