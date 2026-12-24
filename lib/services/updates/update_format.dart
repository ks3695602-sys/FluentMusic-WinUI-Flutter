/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

/// Pure formatting and parsing helpers for the in-app update downloader.
///
/// Kept free of plugins and platform channels so they can be unit tested on
/// every host.

/// Formats a byte count for update progress and file size labels.
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final decimals = value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(decimals)} ${units[unit]}';
}

/// Formats a transfer speed such as `2.4 MB/s`.
String formatDownloadSpeed(double bytesPerSecond) {
  if (!bytesPerSecond.isFinite || bytesPerSecond <= 0) return '';
  return '${formatBytes(bytesPerSecond.round())}/s';
}

/// A parsed HTTP `Content-Range` response header.
class ContentRangeHeader {
  const ContentRangeHeader({
    required this.start,
    required this.end,
    this.total,
  });

  final int start;
  final int end;

  /// Total file size, or `null` when the server reports `*`.
  final int? total;
}

/// Parses `bytes 100-199/200` style headers. Returns `null` for malformed or
/// unsupported ranges.
ContentRangeHeader? parseContentRange(String? header) {
  if (header == null) return null;
  final match = RegExp(
    r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$',
    caseSensitive: false,
  ).firstMatch(header.trim());
  if (match == null) return null;
  final start = int.tryParse(match.group(1)!);
  final end = int.tryParse(match.group(2)!);
  if (start == null || end == null || end < start) return null;
  final totalRaw = match.group(3)!;
  final total = totalRaw == '*' ? null : int.tryParse(totalRaw);
  if (totalRaw != '*' && total == null) return null;
  return ContentRangeHeader(start: start, end: end, total: total);
}

/// Whether an HTTP failure status is worth retrying automatically.
bool isRetryableDownloadStatus(int statusCode) {
  return statusCode == 408 || statusCode == 429 || statusCode >= 500;
}

/// Filesystem-safe release version fragment.
String updateVersionSlug(String version) {
  var value = version.trim();
  if (value.startsWith('v') || value.startsWith('V')) {
    value = value.substring(1);
  }
  value = value.replaceAll(RegExp('[^0-9A-Za-z._-]'), '_');
  return value.isEmpty ? 'update' : value;
}

/// Local APK file name for [version].
String apkFileNameForVersion(String version) {
  return 'FluentMusic-${updateVersionSlug(version)}.apk';
}

/// Partial download file name for [version].
String apkPartFileNameForVersion(String version) {
  return '${apkFileNameForVersion(version)}.part';
}
