/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;

import 'package:musify/services/updates/update_format.dart';
import 'package:musify/services/updates/update_installer.dart';
import 'package:musify/services/updates/update_models.dart';
import 'package:musify/services/updates/update_service.dart';
import 'package:musify/utilities/platform_utils.dart';

/// Maximum number of automatic attempts for one download.
const int kUpdateDownloadMaxAttempts = 3;

const Duration _connectTimeout = Duration(seconds: 30);
const Duration _idleTimeout = Duration(seconds: 30);
const Duration _progressEmitInterval = Duration(milliseconds: 150);
const Duration _keepPartialFor = Duration(days: 7);

const String _keyDownloadedVersion = 'update_downloaded_version';
const String _keyDownloadedPath = 'update_downloaded_path';
const String _keyDownloadedSize = 'update_downloaded_size';
const String _keyDownloadedAt = 'update_downloaded_at';

/// Live progress of the in-app APK download.
class UpdateDownloadProgress {
  const UpdateDownloadProgress({
    required this.receivedBytes,
    required this.totalBytes,
    required this.bytesPerSecond,
    required this.attempt,
    this.verifying = false,
  });

  final int receivedBytes;

  /// Total APK size, or `0` when the server did not report one.
  final int totalBytes;
  final double bytesPerSecond;

  /// 1-based attempt number currently running.
  final int attempt;

  /// True while the finished file is being verified before install.
  final bool verifying;

  double? get fraction {
    if (totalBytes <= 0) return null;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  int get percent => fraction == null ? 0 : (fraction! * 100).round();
}

/// A user-facing download failure.
class UpdateDownloadException implements Exception {
  const UpdateDownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thrown when the user cancels an in-app download.
class UpdateDownloadCancelledException implements Exception {
  const UpdateDownloadCancelledException();

  @override
  String toString() => 'Update download cancelled';
}

class _RetryableDownloadException implements Exception {
  const _RetryableDownloadException(this.message);

  final String message;
}

class _FatalDownloadException implements Exception {
  const _FatalDownloadException(this.message);

  final String message;
}

class _RestartRangeException implements Exception {
  const _RestartRangeException();
}

/// Streams the release APK into app-private storage with resume, retry,
/// integrity checks and live progress.
class UpdateDownloadService {
  UpdateDownloadService._();

  static final UpdateDownloadService instance = UpdateDownloadService._();

  /// Non-null while an APK download is running.
  final ValueNotifier<UpdateDownloadProgress?> progress = ValueNotifier(null);

  /// The last fully downloaded APK that is still ready to install.
  final ValueNotifier<DownloadedUpdate?> downloadedNotifier = ValueNotifier(
    null,
  );

  Future<DownloadedUpdate>? _activeFuture;
  Completer<void>? _cancelCompleter;

  DownloadedUpdate? get downloaded => downloadedNotifier.value;

  bool get isDownloading => _activeFuture != null;

  DownloadedUpdate? downloadedFor(String version) {
    final current = downloaded;
    if (current == null) return null;
    return current.version == cleanVersion(version) ? current : null;
  }

  Box<dynamic>? get _box =>
      Hive.isBoxOpen('settings') ? Hive.box('settings') : null;

  /// Re-reads the downloaded update metadata and validates the APK still
  /// exists. Safe to call while the settings box is not open yet.
  DownloadedUpdate? refreshDownloaded() {
    final box = _box;
    if (box == null) {
      downloadedNotifier.value = null;
      return null;
    }
    final version = box.get(_keyDownloadedVersion)?.toString();
    final path = box.get(_keyDownloadedPath)?.toString();
    final sizeRaw = box.get(_keyDownloadedSize);
    final storedSize = sizeRaw is num
        ? sizeRaw.toInt()
        : int.tryParse(sizeRaw?.toString() ?? '') ?? 0;
    final downloadedAt = DateTime.tryParse(
      box.get(_keyDownloadedAt)?.toString() ?? '',
    );

    DownloadedUpdate? result;
    if (version != null &&
        version.isNotEmpty &&
        path != null &&
        path.isNotEmpty) {
      final file = File(path);
      if (file.existsSync()) {
        final fileSize = file.lengthSync();
        if (fileSize > 0) {
          result = DownloadedUpdate(
            version: cleanVersion(version),
            path: path,
            sizeBytes: storedSize > 0 ? storedSize : fileSize,
            downloadedAt: downloadedAt,
          );
        }
      }
    }
    if (result == null && version != null) {
      unawaited(_clearDownloadedMetadata(box).catchError((_) {}));
    }
    downloadedNotifier.value = result;
    return result;
  }

  /// Downloads [asset] for [release] and stores it for in-app installation.
  ///
  /// Partial files are kept as `.part` files so a failed or cancelled attempt
  /// resumes with an HTTP `Range` request next time. Throws
  /// [UpdateDownloadException] with a readable message on failure and
  /// [UpdateDownloadCancelledException] when [cancel] is called.
  Future<DownloadedUpdate> download(UpdateRelease release, UpdateAsset asset) {
    final active = _activeFuture;
    if (active != null) {
      final cancelled = _cancelCompleter?.isCompleted ?? false;
      if (cancelled) {
        return _restartAfterCancel(active, release, asset);
      }
      return Future<DownloadedUpdate>.error(
        const UpdateDownloadException(
          'An update download is already in progress.',
        ),
      );
    }

    final completer = Completer<void>();
    _cancelCompleter = completer;
    late final Future<DownloadedUpdate> future;
    future = _runDownload(release, asset, completer).whenComplete(() {
      if (identical(_activeFuture, future)) _activeFuture = null;
      if (identical(_cancelCompleter, completer)) _cancelCompleter = null;
      progress.value = null;
    });
    _activeFuture = future;
    return future;
  }

  Future<DownloadedUpdate> _restartAfterCancel(
    Future<DownloadedUpdate> active,
    UpdateRelease release,
    UpdateAsset asset,
  ) async {
    try {
      return await active;
    } catch (_) {
      // The cancelled attempt is expected to fail; start a fresh attempt.
    }
    return download(release, asset);
  }

  /// Requests cancellation of the running download. The partial file is kept
  /// so the next download can resume from where it stopped.
  Future<void> cancel() async {
    final completer = _cancelCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  Future<DownloadedUpdate> _runDownload(
    UpdateRelease release,
    UpdateAsset asset,
    Completer<void> cancel,
  ) async {
    final version = cleanVersion(release.version);
    progress.value = UpdateDownloadProgress(
      receivedBytes: 0,
      totalBytes: asset.sizeBytes,
      bytesPerSecond: 0,
      attempt: 1,
    );

    if (!isAndroidPlatform) {
      throw const UpdateDownloadException(
        'In-app update downloads are only available on Android.',
      );
    }
    final url = Uri.tryParse(asset.downloadUrl);
    if (url == null || !url.hasScheme) {
      throw const UpdateDownloadException(
        'This release does not have a valid download link.',
      );
    }
    final directoryPath = await UpdateInstaller.instance.updateDirectory();
    if (directoryPath == null || directoryPath.isEmpty) {
      throw const UpdateDownloadException(
        'Could not prepare the app update folder.',
      );
    }
    final directory = Directory(directoryPath);
    if (!directory.existsSync()) {
      await directory.create(recursive: true);
    }

    final partFile = File(
      '${directory.path}/${apkPartFileNameForVersion(version)}',
    );
    final finalFile = File(
      '${directory.path}/${apkFileNameForVersion(version)}',
    );
    final previous = downloadedNotifier.value ?? refreshDownloaded();
    if (previous != null && previous.version != version) {
      await clearDownloaded();
    }
    await _deleteOtherFiles(directory, keep: {partFile, finalFile});

    _throwIfCancelled(cancel);
    var lastError = 'Download failed. Check your connection and try again.';
    for (var attempt = 1; attempt <= kUpdateDownloadMaxAttempts; attempt++) {
      _throwIfCancelled(cancel);
      try {
        await _downloadAttempt(
          url: url,
          partFile: partFile,
          expectedSize: asset.sizeBytes,
          attempt: attempt,
          cancel: cancel,
        );
        await _verifyDownload(partFile, asset, attempt);
        return await _finalizeDownload(
          partFile: partFile,
          finalFile: finalFile,
          directory: directory,
          release: release,
        );
      } on UpdateDownloadCancelledException {
        rethrow;
      } on _FatalDownloadException catch (error) {
        throw UpdateDownloadException(error.message);
      } catch (error) {
        _throwIfCancelled(cancel);
        if (error is _RestartRangeException) {
          lastError = 'The download could not resume. Please try again.';
        } else {
          lastError = _describeDownloadError(error);
        }
        if (attempt >= kUpdateDownloadMaxAttempts) break;
        _showRetryProgress(attempt + 1);
        await _retryDelay(attempt, cancel);
      }
    }
    throw UpdateDownloadException(lastError);
  }

  Future<void> _downloadAttempt({
    required Uri url,
    required File partFile,
    required int expectedSize,
    required int attempt,
    required Completer<void> cancel,
  }) async {
    // A stale Range offset (416 or mismatched Content-Range) gets one clean
    // restart from byte zero before surfacing an error.
    for (var restart = 0; restart < 2; restart++) {
      try {
        await _downloadOnce(
          url: url,
          partFile: partFile,
          expectedSize: expectedSize,
          attempt: attempt,
          cancel: cancel,
        );
        return;
      } on _RestartRangeException {
        await _deleteQuietly(partFile);
        if (restart == 1) rethrow;
      }
    }
  }

  Future<void> _downloadOnce({
    required Uri url,
    required File partFile,
    required int expectedSize,
    required int attempt,
    required Completer<void> cancel,
  }) async {
    final existing = partFile.existsSync() ? await partFile.length() : 0;
    final client = http.Client();
    RandomAccessFile? raf;
    try {
      final request = http.AbortableRequest(
        'GET',
        url,
        abortTrigger: cancel.future,
      );
      request.headers.addAll({
        'User-Agent': 'FluentMusic-Updater',
        'Accept': 'application/octet-stream',
        // Byte ranges must line up with the raw APK on disk, never a
        // compressed transfer encoding.
        'Accept-Encoding': 'identity',
        if (existing > 0) 'Range': 'bytes=$existing-',
      });

      final streamed = await client.send(request).timeout(_connectTimeout);
      final status = streamed.statusCode;
      _throwIfCancelled(cancel);

      if (status == 416 && existing > 0) {
        await streamed.stream.drain<void>();
        throw const _RestartRangeException();
      }
      if (status != 200 && status != 206) {
        await streamed.stream.drain<void>();
        final message = _statusMessage(status);
        if (isRetryableDownloadStatus(status)) {
          throw _RetryableDownloadException(message);
        }
        throw _FatalDownloadException(message);
      }

      var append = false;
      var startOffset = 0;
      var totalBytes = expectedSize > 0 ? expectedSize : 0;

      if (status == 206) {
        final range = parseContentRange(streamed.headers['content-range']);
        if (range == null || range.start != existing) {
          await streamed.stream.drain<void>();
          throw const _RestartRangeException();
        }
        append = existing > 0;
        startOffset = existing;
        if (range.total != null && range.total! > 0) {
          totalBytes = range.total!;
        }
      } else {
        final contentLength = int.tryParse(
          streamed.headers['content-length'] ?? '',
        );
        if (contentLength != null && contentLength > 0) {
          totalBytes = contentLength;
        }
      }

      raf = await partFile.open(
        mode: append ? FileMode.append : FileMode.write,
      );
      var received = startOffset;
      var sampleBytes = startOffset;
      var speed = 0.0;
      final stopwatch = Stopwatch()..start();
      var lastEmitElapsed = Duration.zero;

      void emit() {
        progress.value = UpdateDownloadProgress(
          receivedBytes: received,
          totalBytes: totalBytes,
          bytesPerSecond: speed,
          attempt: attempt,
        );
      }

      emit();

      await for (final chunk in streamed.stream.timeout(_idleTimeout)) {
        _throwIfCancelled(cancel);
        if (chunk.isEmpty) continue;
        await raf.writeFrom(chunk);
        received += chunk.length;
        if (totalBytes > 0 && received > totalBytes) {
          throw const _FatalDownloadException(
            'The downloaded update was larger than expected.',
          );
        }
        final elapsed = stopwatch.elapsed;
        final sinceEmit = elapsed - lastEmitElapsed;
        final reachedEnd = totalBytes > 0 && received >= totalBytes;
        if (sinceEmit >= _progressEmitInterval || reachedEnd) {
          final deltaMicros = sinceEmit.inMicroseconds;
          if (deltaMicros > 0) {
            final instantSpeed =
                (received - sampleBytes) / (deltaMicros / 1000000);
            speed = speed <= 0
                ? instantSpeed
                : speed * 0.65 + instantSpeed * 0.35;
          }
          sampleBytes = received;
          lastEmitElapsed = elapsed;
          emit();
        }
      }
      await raf.flush();
      await raf.close();
      raf = null;
      _throwIfCancelled(cancel);
      emit();

      final fileLength = await partFile.length();
      if (fileLength <= 0) {
        throw const _RetryableDownloadException(
          'The download was empty. Retrying…',
        );
      }
      if (totalBytes > 0 && fileLength != totalBytes) {
        throw const _RetryableDownloadException(
          'The download stopped early. Retrying…',
        );
      }
      if (expectedSize > 0 && fileLength != expectedSize) {
        throw const _RetryableDownloadException(
          'The download size did not match. Retrying…',
        );
      }
    } finally {
      if (raf != null) {
        try {
          await raf.close();
        } on FileSystemException {
          // The request failed; closing the partial file is best-effort.
        }
      }
      client.close();
    }
  }

  Future<void> _verifyDownload(
    File partFile,
    UpdateAsset asset,
    int attempt,
  ) async {
    final size = await partFile.length();
    progress.value = UpdateDownloadProgress(
      receivedBytes: size,
      totalBytes: size,
      bytesPerSecond: 0,
      attempt: attempt,
      verifying: true,
    );

    final digest = asset.digest;
    if (digest != null && digest.toLowerCase().startsWith('sha256:')) {
      final expected = digest.substring(7).trim().toLowerCase();
      if (expected.isNotEmpty) {
        final actual = (await sha256.bind(partFile.openRead()).first)
            .toString();
        if (actual != expected) {
          await _deleteQuietly(partFile);
          throw const _FatalDownloadException(
            'The downloaded update failed its integrity check. Please try again.',
          );
        }
      }
    }

    final raf = await partFile.open();
    try {
      final header = await raf.read(4);
      if (header.length < 2 || header[0] != 0x50 || header[1] != 0x4B) {
        await _deleteQuietly(partFile);
        throw const _FatalDownloadException(
          'The downloaded file is not a valid APK. Please try again.',
        );
      }
    } finally {
      await raf.close();
    }
  }

  Future<DownloadedUpdate> _finalizeDownload({
    required File partFile,
    required File finalFile,
    required Directory directory,
    required UpdateRelease release,
  }) async {
    if (finalFile.existsSync()) {
      await finalFile.delete();
    }
    await partFile.rename(finalFile.path);
    final sizeBytes = await finalFile.length();
    final version = cleanVersion(release.version);
    final downloadedAt = DateTime.now();
    final update = DownloadedUpdate(
      version: version,
      path: finalFile.path,
      sizeBytes: sizeBytes,
      downloadedAt: downloadedAt,
    );

    final box = _box;
    if (box != null) {
      await box.put(_keyDownloadedVersion, version);
      await box.put(_keyDownloadedPath, finalFile.path);
      await box.put(_keyDownloadedSize, sizeBytes);
      await box.put(_keyDownloadedAt, downloadedAt.toIso8601String());
    }
    downloadedNotifier.value = update;
    await UpdateService.instance.clearDeferredFor(version);
    await _deleteOtherFiles(directory, keep: {finalFile});
    return update;
  }

  /// Deletes an already-installed or obsolete downloaded APK and stale files.
  ///
  /// Best-effort startup hygiene: storage errors are ignored so they can never
  /// interrupt launch.
  Future<void> reconcileDownloadedUpdate({
    required String currentVersion,
  }) async {
    try {
      final existing = refreshDownloaded();
      if (existing != null &&
          compareVersions(existing.version, cleanVersion(currentVersion)) <=
              0) {
        await clearDownloaded();
      }
      if (!isAndroidPlatform) return;
      final directoryPath = await UpdateInstaller.instance.updateDirectory();
      if (directoryPath == null || directoryPath.isEmpty) return;
      final directory = Directory(directoryPath);
      if (!directory.existsSync()) return;
      final keep = downloadedNotifier.value;
      final keepPath = keep == null ? null : File(keep.path).absolute.path;
      for (final entity in directory.listSync()) {
        if (entity is! File) continue;
        if (keepPath != null && entity.absolute.path == keepPath) continue;
        final segments = entity.uri.pathSegments;
        final name = segments.isEmpty ? '' : segments.last;
        if (name.endsWith('.apk.part')) {
          final age = DateTime.now().difference(entity.lastModifiedSync());
          if (!age.isNegative && age < _keepPartialFor) continue;
        }
        await _deleteQuietly(entity);
      }
    } catch (_) {
      // Update cleanup is best-effort and must never disturb startup.
    }
  }

  Future<void> clearDownloaded() async {
    final current = downloadedNotifier.value;
    final box = _box;
    if (box != null) {
      await _clearDownloadedMetadata(box);
    }
    downloadedNotifier.value = null;
    if (current != null) {
      await _deleteQuietly(File(current.path));
    }
  }

  Future<void> _clearDownloadedMetadata(Box<dynamic> box) async {
    await box.delete(_keyDownloadedVersion);
    await box.delete(_keyDownloadedPath);
    await box.delete(_keyDownloadedSize);
    await box.delete(_keyDownloadedAt);
  }

  Future<void> _deleteOtherFiles(
    Directory directory, {
    required Set<File> keep,
  }) async {
    if (!directory.existsSync()) return;
    final keepPaths = {for (final file in keep) file.absolute.path};
    for (final entity in directory.listSync()) {
      if (entity is! File) continue;
      if (keepPaths.contains(entity.absolute.path)) continue;
      await _deleteQuietly(entity);
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (file.existsSync()) await file.delete();
    } on FileSystemException {
      // Best-effort cleanup in app-private storage.
    }
  }

  void _showRetryProgress(int nextAttempt) {
    final current = progress.value;
    if (current == null) return;
    progress.value = UpdateDownloadProgress(
      receivedBytes: current.receivedBytes,
      totalBytes: current.totalBytes,
      bytesPerSecond: 0,
      attempt: nextAttempt,
    );
  }

  Future<void> _retryDelay(int attempt, Completer<void> cancel) async {
    final delay = Duration(seconds: attempt == 1 ? 2 : 4);
    await Future.any<void>([Future<void>.delayed(delay), cancel.future]);
    _throwIfCancelled(cancel);
  }

  void _throwIfCancelled(Completer<void> cancel) {
    if (cancel.isCompleted) {
      throw const UpdateDownloadCancelledException();
    }
  }

  String _statusMessage(int status) {
    if (status == 404) {
      return 'This update build is not available on GitHub yet. Try again shortly.';
    }
    if (status == 403) {
      return 'GitHub blocked the download. Try again later.';
    }
    if (status == 429) {
      return 'GitHub is limiting downloads right now. Try again in a few minutes.';
    }
    if (status >= 500) {
      return 'GitHub is having trouble right now. Try again in a moment.';
    }
    return 'GitHub returned HTTP $status. Try again later.';
  }

  String _describeDownloadError(Object error) {
    if (error is UpdateDownloadException) return error.message;
    if (error is _RetryableDownloadException) return error.message;
    if (error is _FatalDownloadException) return error.message;
    if (error is TimeoutException) {
      return 'The download timed out. Check your connection and try again.';
    }
    if (error is SocketException || error is http.ClientException) {
      return 'Connection lost while downloading. Check your connection and try again.';
    }
    return 'Download failed. Check your connection and try again.';
  }
}
