import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/updates/update_feed.dart';
import 'package:musify/services/updates/update_models.dart';

const String _sampleFeed = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xml:lang="en-US">
  <id>tag:github.com,2008:https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases</id>
  <title>Release notes from FluentMusic-WinUI-Flutter</title>
  <updated>2026-12-24T11:27:16Z</updated>
  <entry>
    <id>tag:github.com,2008:Repository/1444510652/v1.5.8</id>
    <updated>2026-12-24T11:46:10Z</updated>
    <link rel="alternate" type="text/html" href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/tag/v1.5.8"/>
    <title>FluentMusic v1.5.8</title>
    <content type="html">&lt;h2&gt;Android&lt;/h2&gt;
&lt;ul&gt;
&lt;li&gt;&lt;code&gt;FluentMusic-universal-release.apk&lt;/code&gt; - one universal build.&lt;/li&gt;
&lt;/ul&gt;
&lt;p&gt;It&amp;#39;s faster &amp;amp; calmer &amp;mdash; enjoy.&lt;/p&gt;</content>
  </entry>
  <entry>
    <id>tag:github.com,2008:Repository/1444510652/win-v0.5.0</id>
    <updated>2026-12-22T12:17:11Z</updated>
    <link rel="alternate" type="text/html" href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/tag/win-v0.5.0"/>
    <title>FluentMusic for Windows 0.5.0</title>
    <content type="html">&lt;p&gt;Windows build.&lt;/p&gt;</content>
  </entry>
  <entry>
    <id>tag:github.com,2008:Repository/1444510652/glass-showcase-v1.17.3</id>
    <updated>2026-11-14T03:38:10Z</updated>
    <link rel="alternate" type="text/html" href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/tag/glass-showcase-v1.17.3"/>
    <title>Glass Showcase 1.17.3</title>
    <content type="html">&lt;p&gt;Showcase.&lt;/p&gt;</content>
  </entry>
  <entry>
    <id>tag:github.com,2008:Repository/1444510652/v1.6.0-beta.1</id>
    <updated>2026-12-25T00:00:00Z</updated>
    <link rel="alternate" type="text/html" href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/tag/v1.6.0-beta.1"/>
    <title>FluentMusic v1.6.0 beta</title>
    <content type="html">&lt;p&gt;Beta.&lt;/p&gt;</content>
  </entry>
  <entry>
    <id>tag:github.com,2008:Repository/1444510652/v1.5.7</id>
    <updated>2026-11-30T05:42:01Z</updated>
    <link rel="alternate" type="text/html" href="https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/tag/v1.5.7"/>
    <title>FluentMusic v1.5.7</title>
    <content type="html">&lt;p&gt;Older release.&lt;/p&gt;</content>
  </entry>
</feed>''';

void main() {
  group('parseReleasesAtom', () {
    test('keeps only stable vX.Y.Z app releases', () {
      final releases = parseReleasesAtom(_sampleFeed);

      expect(releases.map((release) => release.tagName).toList(), [
        'v1.5.8',
        'v1.5.7',
      ]);
    });

    test('maps the latest release, notes and APK asset URL', () {
      final latest = parseReleasesAtom(_sampleFeed).first;

      expect(latest.version, '1.5.8');
      expect(latest.title, 'FluentMusic v1.5.8');
      expect(
        latest.pageUrl,
        'https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/tag/v1.5.8',
      );
      expect(latest.publishedAt, DateTime.utc(2026, 12, 24, 11, 46, 10));
      expect(latest.prerelease, isFalse);
      expect(latest.draft, isFalse);
      expect(latest.assets, hasLength(1));
      expect(latest.assets.single.name, updateAndroidAssetName);
      expect(
        latest.assets.single.downloadUrl,
        'https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/download/v1.5.8/FluentMusic-universal-release.apk',
      );
      expect(isReleaseEligible(latest, android: true, windows: false), isTrue);
      expect(
        selectAsset(latest, android: true, windows: false)?.name,
        'FluentMusic-universal-release.apk',
      );

      expect(latest.notes, contains('Android'));
      expect(latest.notes, contains('• FluentMusic-universal-release.apk'));
      expect(latest.notes, contains("It's faster & calmer — enjoy."));
      expect(latest.notes, isNot(contains('<')));
      expect(latest.notes, isNot(contains('&lt;')));
      expect(latest.notes, isNot(contains('&#39;')));
    });

    test('falls back to the feed id when a link is missing', () {
      const feed = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <id>tag:github.com,2008:Repository/1444510652/v1.5.8</id>
    <updated>2026-12-24T11:46:10Z</updated>
    <title>FluentMusic v1.5.8</title>
    <content type="html">Notes</content>
  </entry>
</feed>''';

      final releases = parseReleasesAtom(feed);

      expect(releases, hasLength(1));
      expect(releases.single.tagName, 'v1.5.8');
      expect(
        releases.single.pageUrl,
        'https://github.com/ks3695602-sys/FluentMusic-WinUI-Flutter/releases/tag/v1.5.8',
      );
    });

    test('throws on malformed XML', () {
      expect(() => parseReleasesAtom('<feed><entry>'), throwsA(anything));
    });
  });

  group('htmlToPlainText', () {
    test('converts headings, bullets and entities into readable text', () {
      final text = htmlToPlainText(
        '<h2>Highlights</h2><ul><li><strong>One</strong></li>'
        '<li>Two &amp; three</li></ul><p>Done&nbsp;now.</p>',
      );

      expect(text, 'Highlights\n• One\n• Two & three\nDone now.');
    });

    test('returns an empty string for empty input', () {
      expect(htmlToPlainText('  '), '');
    });
  });
}
