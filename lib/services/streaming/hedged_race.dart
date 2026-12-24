/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'dart:async';

/// One attempt in a hedged race.
///
/// Return a non-null value to win the race, `null` to report "no result from
/// this attempt", or throw to report a failed attempt. Both `null` and an error
/// free the attempt's slot immediately so the next attempt can start.
typedef HedgedAttempt<T> = Future<T?> Function(int index);

/// Outcome of [runHedged].
class HedgedRaceResult<T> {
  const HedgedRaceResult({
    this.value,
    this.winnerIndex,
    this.error,
    this.stackTrace,
    required this.attempts,
  });

  /// The first non-null value produced by an attempt, when one arrived.
  final T? value;

  /// Index of the attempt that produced [value].
  final int? winnerIndex;

  /// The last error seen when no attempt produced a value.
  final Object? error;
  final StackTrace? stackTrace;

  /// How many attempts were started.
  final int attempts;

  bool get succeeded => value != null;
}

/// Runs up to [taskCount] attempts with hedging.
///
/// Attempt 0 starts immediately. If it has not produced a value after
/// [hedgeDelay], the next attempt starts alongside it instead of waiting for
/// the first one to finish. An attempt that returns `null` or throws frees its
/// slot at once, so its replacement starts without waiting for the hedge timer.
/// The first non-null value wins and later completions are ignored.
///
/// At most [maxInFlight] attempts run at once. When [shouldStop] returns true
/// for an error, no further attempt starts and the race fails fast with that
/// error. The whole race is bounded by [budget].
Future<HedgedRaceResult<T>> runHedged<T>({
  required int taskCount,
  required HedgedAttempt<T> attempt,
  required Duration hedgeDelay,
  required Duration budget,
  int maxInFlight = 2,
  Duration? perAttemptTimeout,
  bool Function(Object error)? shouldStop,
  void Function(int index, Object error, StackTrace stackTrace)? onError,
  void Function(int index, T value)? onSuccess,
}) {
  if (taskCount <= 0) {
    return Future.value(const HedgedRaceResult(attempts: 0));
  }

  final limit = maxInFlight < 1 ? 1 : maxInFlight;
  final completer = Completer<HedgedRaceResult<T>>();
  var nextIndex = 0;
  var inFlight = 0;
  var attempts = 0;
  var finished = false;
  Object? lastError;
  StackTrace? lastStackTrace;
  Timer? hedgeTimer;
  Timer? budgetTimer;

  // Declared up front because the attempts call each other.
  late final void Function() launch;
  late final void Function() armHedge;
  late final void Function(int index, Object error, StackTrace stackTrace)
  handleFailure;
  late final void Function() handleEmpty;

  void finish({
    T? value,
    int? winnerIndex,
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (finished) return;
    finished = true;
    hedgeTimer?.cancel();
    budgetTimer?.cancel();
    completer.complete(
      HedgedRaceResult<T>(
        value: value,
        winnerIndex: winnerIndex,
        error: error,
        stackTrace: stackTrace,
        attempts: attempts,
      ),
    );
  }

  void finishExhausted() {
    finish(error: lastError, stackTrace: lastStackTrace);
  }

  armHedge = () {
    hedgeTimer?.cancel();
    if (finished || nextIndex >= taskCount || inFlight >= limit) return;
    hedgeTimer = Timer(hedgeDelay, () {
      if (finished || nextIndex >= taskCount || inFlight >= limit) return;
      launch();
    });
  };

  handleFailure = (index, error, stackTrace) {
    if (finished) return;
    lastError = error;
    lastStackTrace = stackTrace;
    try {
      onError?.call(index, error, stackTrace);
    } catch (_) {
      // A diagnostics callback must never break resolution.
    }
    if (shouldStop?.call(error) ?? false) {
      finish(error: error, stackTrace: stackTrace);
      return;
    }
    if (nextIndex < taskCount && inFlight < limit) {
      launch();
    } else if (inFlight == 0 && nextIndex >= taskCount) {
      finishExhausted();
    }
  };

  handleEmpty = () {
    if (finished) return;
    if (nextIndex < taskCount && inFlight < limit) {
      launch();
    } else if (inFlight == 0 && nextIndex >= taskCount) {
      finishExhausted();
    }
  };

  launch = () {
    if (finished || nextIndex >= taskCount || inFlight >= limit) return;
    final index = nextIndex++;
    inFlight++;
    attempts++;

    Future<T?> future;
    try {
      future = attempt(index);
    } catch (error, stackTrace) {
      inFlight--;
      handleFailure(index, error, stackTrace);
      return;
    }

    if (perAttemptTimeout != null) {
      future = future.timeout(
        perAttemptTimeout,
        onTimeout: () => throw TimeoutException(
          'Attempt $index timed out',
          perAttemptTimeout,
        ),
      );
    }

    armHedge();
    future.then<void>(
      (value) {
        if (finished) return;
        inFlight--;
        if (value != null) {
          try {
            onSuccess?.call(index, value);
          } catch (_) {
            // A diagnostics callback must never break resolution.
          }
          finish(value: value, winnerIndex: index);
          return;
        }
        handleEmpty();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (finished) return;
        inFlight--;
        handleFailure(index, error, stackTrace);
      },
    );
  };

  budgetTimer = Timer(budget, () {
    if (finished) return;
    finish(
      error:
          lastError ??
          TimeoutException(
            'Hedged race exceeded its ${budget.inMilliseconds}ms budget',
          ),
      stackTrace: lastStackTrace,
    );
  });

  launch();
  return completer.future;
}
