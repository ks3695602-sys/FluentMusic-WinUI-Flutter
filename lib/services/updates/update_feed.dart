/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:musify/constants/version.dart';
import 'package:musify/services/updates/update_models.dart';
import 'package:xml/xml.dart';

/// Public GitHub Releases Atom feed.
///
/// Unlike the anonymous REST API (60 requests/hour per IP), the releases feed
/// is not subject to the API rate limit, so frequent checks keep working on
/// shared mobile/carrier IPs. It also supports conditional GET via ETag.
const String updateReleasesFeed = '$appRepoUrl/releases.atom';

/// Asset name uploaded by the Android release workflow for every `v*` tag.
const String updateAndroidAssetName = 'FluentMusic-universal-release.apk';

/// Stable app release tags such as `v1.5.8`.
///
/// Windows (`win-v*`), showcase and hyphenated prerelease tags are skipped.
final RegExp _stableReleaseTag = RegExp(r'^[vV]\d+(?:\.\d+)+$');

/// Parses GitHub's releases Atom feed into stable Android releases.
///
/// The feed does not list release assets, so the universal APK download URL is
/// derived from the tag using the asset name the release workflow uploads.
List<UpdateRelease> parseReleasesAtom(String body) {
  final document = XmlDocument.parse(body);
  final releases = <UpdateRelease>[];

  for (final entry in document.findAllElements('entry')) {
    final link = _alternateLink(entry);
    final tag = _extractTag(link: link, id: _childText(entry, 'id'));
    if (tag == null || !_stableReleaseTag.hasMatch(tag)) continue;

    final title = _childText(entry, 'title');
    final updated = _childText(entry, 'updated');
    final content = _childText(entry, 'content');
    final encodedTag = Uri.encodeComponent(tag);

    releases.add(
      UpdateRelease(
        tagName: tag,
        version: cleanVersion(tag),
        title: title.isNotEmpty ? title : tag,
        notes: htmlToPlainText(content),
        pageUrl: link ?? '$appRepoUrl/releases/tag/$encodedTag',
        publishedAt: DateTime.tryParse(updated)?.toUtc(),
        assets: [
          UpdateAsset(
            name: updateAndroidAssetName,
            downloadUrl:
                '$appRepoUrl/releases/download/$encodedTag/$updateAndroidAssetName',
          ),
        ],
      ),
    );
  }

  return releases;
}

String _childText(XmlElement parent, String localName) {
  for (final element in parent.childElements) {
    if (element.name.local == localName) {
      return element.innerText.trim();
    }
  }
  return '';
}

String? _alternateLink(XmlElement entry) {
  for (final element in entry.childElements) {
    if (element.name.local != 'link') continue;
    final rel = element.getAttribute('rel');
    if (rel != null && rel != 'alternate') continue;
    final href = element.getAttribute('href');
    if (href != null && href.isNotEmpty) return href;
  }
  return null;
}

String? _extractTag({String? link, required String id}) {
  if (link != null) {
    final uri = Uri.tryParse(link);
    final segments = uri?.pathSegments ?? const <String>[];
    final index = segments.indexOf('tag');
    if (index >= 0 && index + 1 < segments.length) {
      return segments[index + 1];
    }
  }
  if (id.isEmpty) return null;
  final slash = id.lastIndexOf('/');
  if (slash < 0 || slash == id.length - 1) return null;
  return id.substring(slash + 1);
}

/// Converts the HTML release notes in the Atom feed into readable plain text
/// for the update prompt (which renders a plain `Text` widget).
String htmlToPlainText(String html) {
  if (html.trim().isEmpty) return '';

  var text = html.replaceAll(RegExp(r'\r?\n'), ' ');
  text = text.replaceAll(
    RegExp(r'<\s*li(?:\s[^>]*)?>', caseSensitive: false),
    '• ',
  );
  text = text.replaceAll(
    RegExp(
      r'<\s*(?:br|/p|/div|/li|/h[1-6]|/ul|/ol|/blockquote)\s*/?>',
      caseSensitive: false,
    ),
    '\n',
  );
  text = text.replaceAll(
    RegExp(
      r'<\s*(?:h[1-6]|p|div|ul|ol|blockquote)(?:\s[^>]*)?>',
      caseSensitive: false,
    ),
    '\n',
  );
  text = text.replaceAll(RegExp('<[^>]*>'), '');
  text = _decodeEntities(text);
  text = text.replaceAll(RegExp(r'[ \t]+'), ' ');
  text = text.replaceAll(RegExp(r' *\n *'), '\n');
  text = text.replaceAll(RegExp(r'\n{2,}'), '\n');
  return text.trim();
}

String _decodeEntities(String input) {
  return input.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (
    match,
  ) {
    final entity = match.group(1)!;
    if (entity.startsWith('#x') || entity.startsWith('#X')) {
      final code = int.tryParse(entity.substring(2), radix: 16);
      return code == null ? match.group(0)! : String.fromCharCode(code);
    }
    if (entity.startsWith('#')) {
      final code = int.tryParse(entity.substring(1));
      return code == null ? match.group(0)! : String.fromCharCode(code);
    }
    switch (entity) {
      case 'amp':
        return '&';
      case 'lt':
        return '<';
      case 'gt':
        return '>';
      case 'quot':
        return '"';
      case 'apos':
        return "'";
      case 'nbsp':
        return ' ';
      case 'mdash':
        return '—';
      case 'ndash':
        return '–';
      case 'hellip':
        return '…';
      case 'lsquo':
        return '‘';
      case 'rsquo':
        return '’';
      case 'ldquo':
        return '“';
      case 'rdquo':
        return '”';
      case 'copy':
        return '©';
      default:
        return match.group(0)!;
    }
  });
}
