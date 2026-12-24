/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/streaming/hedged_race.dart';

Future<void> _sleep(int milliseconds) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void main() {
  group('runHedged', () {
    test(
      'returns a fast first value without starting other attempts',
      () async {
        var started = 0;
        final result = await runHedged<String>(
          taskCount: 3,
          hedgeDelay: const Duration(milliseconds: 50),
          budget: const Duration(seconds: 1),
          attempt: (index) async {
            started++;
            return 'value-$index';
          },
        );

        expect(result.value, 'value-0');
        expect(result.winnerIndex, 0);
        expect(result.attempts, 1);
        expect(started, 1);
        expect(result.error, isNull);
      },
    );

    test('starts the next attempt immediately when one returns null', () async {
      final watch = Stopwatch()..start();
      final result = await runHedged<String>(
        taskCount: 2,
        hedgeDelay: const Duration(seconds: 5),
        budget: const Duration(seconds: 10),
        attempt: (index) async {
          if (index == 0) {
            await _sleep(5);
            return null;
          }
          return 'second';
        },
      );

      expect(result.value, 'second');
      expect(result.winnerIndex, 1);
      expect(result.attempts, 2);
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });

    test('hedges a slow attempt and lets the faster fallback win', () async {
      final watch = Stopwatch()..start();
      final result = await runHedged<String>(
        taskCount: 2,
        hedgeDelay: const Duration(milliseconds: 20),
        budget: const Duration(seconds: 2),
        attempt: (index) async {
          if (index == 0) {
            await _sleep(400);
            return 'slow';
          }
          await _sleep(5);
          return 'fast';
        },
      );

      expect(result.value, 'fast');
      expect(result.winnerIndex, 1);
      expect(result.attempts, 2);
      expect(watch.elapsedMilliseconds, lessThan(350));
    });

    test('keeps the primary when it finishes before the hedge delay', () async {
      final result = await runHedged<String>(
        taskCount: 2,
        hedgeDelay: const Duration(milliseconds: 100),
        budget: const Duration(seconds: 1),
        attempt: (index) async {
          if (index == 0) {
            await _sleep(10);
            return 'primary';
          }
          return 'fallback';
        },
      );

      expect(result.value, 'primary');
      expect(result.winnerIndex, 0);
      expect(result.attempts, 1);
    });

    test('reports failures through onError and keeps racing', () async {
      final failures = <int>[];
      final result = await runHedged<String>(
        taskCount: 2,
        hedgeDelay: const Duration(milliseconds: 50),
        budget: const Duration(seconds: 1),
        attempt: (index) async {
          if (index == 0) throw StateError('first failed');
          return 'recovered';
        },
        onError: (index, error, stackTrace) => failures.add(index),
      );

      expect(result.value, 'recovered');
      expect(result.winnerIndex, 1);
      expect(result.attempts, 2);
      expect(failures, [0]);
    });

    test('fails fast when shouldStop accepts an error', () async {
      var secondStarted = false;
      final result = await runHedged<String>(
        taskCount: 3,
        hedgeDelay: const Duration(milliseconds: 50),
        budget: const Duration(seconds: 1),
        attempt: (index) async {
          if (index == 0) throw StateError('Video is unplayable');
          secondStarted = true;
          return 'never';
        },
        shouldStop: (error) => error.toString().contains('unplayable'),
      );

      expect(result.value, isNull);
      expect(result.error, isA<StateError>());
      expect(result.attempts, 1);
      expect(secondStarted, isFalse);
    });

    test('times out a stuck attempt and moves on', () async {
      final failures = <Object>[];
      final never = Completer<String?>();
      final result = await runHedged<String>(
        taskCount: 2,
        hedgeDelay: const Duration(seconds: 1),
        budget: const Duration(seconds: 2),
        perAttemptTimeout: const Duration(milliseconds: 25),
        attempt: (index) {
          if (index == 0) return never.future;
          return Future.value('next');
        },
        onError: (index, error, stackTrace) => failures.add(error),
      );

      expect(result.value, 'next');
      expect(result.winnerIndex, 1);
      expect(result.attempts, 2);
      expect(failures.single, isA<TimeoutException>());
    });

    test('keeps the last error when every attempt fails', () async {
      final result = await runHedged<String>(
        taskCount: 2,
        hedgeDelay: const Duration(milliseconds: 20),
        budget: const Duration(seconds: 1),
        attempt: (index) async {
          throw StateError('failure-$index');
        },
      );

      expect(result.value, isNull);
      expect(result.error.toString(), contains('failure-1'));
      expect(result.attempts, 2);
    });

    test('returns no error when every attempt simply has no result', () async {
      final result = await runHedged<String>(
        taskCount: 3,
        hedgeDelay: const Duration(milliseconds: 5),
        budget: const Duration(seconds: 1),
        attempt: (index) async => null,
      );

      expect(result.value, isNull);
      expect(result.error, isNull);
      expect(result.attempts, 3);
    });

    test('never exceeds maxInFlight attempts at once', () async {
      var active = 0;
      var peak = 0;
      final result = await runHedged<String>(
        taskCount: 5,
        hedgeDelay: const Duration(milliseconds: 5),
        budget: const Duration(seconds: 2),
        attempt: (index) async {
          active++;
          if (active > peak) peak = active;
          await _sleep(25);
          active--;
          return null;
        },
      );

      expect(result.attempts, 5);
      expect(peak, lessThanOrEqualTo(2));
      expect(result.value, isNull);
    });

    test('bounds the whole race with the budget', () async {
      final never = Completer<String?>();
      final watch = Stopwatch()..start();
      final result = await runHedged<String>(
        taskCount: 1,
        hedgeDelay: const Duration(seconds: 1),
        budget: const Duration(milliseconds: 30),
        attempt: (index) => never.future,
      );

      expect(result.value, isNull);
      expect(result.error, isA<TimeoutException>());
      expect(watch.elapsedMilliseconds, lessThan(500));
    });

    test('ignores a late loser after a winner finished', () async {
      final winners = <String>[];
      final result = await runHedged<String>(
        taskCount: 2,
        hedgeDelay: const Duration(milliseconds: 5),
        budget: const Duration(seconds: 1),
        attempt: (index) async {
          if (index == 0) {
            await _sleep(10);
            return 'winner';
          }
          await _sleep(60);
          return 'loser';
        },
        onSuccess: (index, value) => winners.add(value),
      );

      await _sleep(100);
      expect(result.value, 'winner');
      expect(result.winnerIndex, 0);
      expect(winners, ['winner']);
    });

    test('handles an empty attempt list', () async {
      final result = await runHedged<String>(
        taskCount: 0,
        hedgeDelay: const Duration(milliseconds: 10),
        budget: const Duration(seconds: 1),
        attempt: (index) async => 'never',
      );

      expect(result.value, isNull);
      expect(result.error, isNull);
      expect(result.attempts, 0);
    });
  });
}
