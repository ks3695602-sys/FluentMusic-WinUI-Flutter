/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/updates/update_cadence.dart';

void main() {
  final now = DateTime.utc(2026, 12, 24, 12);

  bool allowed({
    bool autoChecksEnabled = true,
    bool offline = false,
    bool fdroidBuild = false,
    bool appResumed = true,
    DateTime? lastAttemptAt,
    DateTime? at,
  }) {
    return shouldRunAutoUpdateCheck(
      autoChecksEnabled: autoChecksEnabled,
      offline: offline,
      fdroidBuild: fdroidBuild,
      appResumed: appResumed,
      lastAttemptAt: lastAttemptAt,
      now: at ?? now,
    );
  }

  bool openAllowed({
    bool autoChecksEnabled = true,
    bool offline = false,
    bool fdroidBuild = false,
    bool appResumed = true,
    DateTime? lastAttemptAt,
    DateTime? at,
  }) {
    return shouldRunOpenUpdateCheck(
      autoChecksEnabled: autoChecksEnabled,
      offline: offline,
      fdroidBuild: fdroidBuild,
      appResumed: appResumed,
      lastAttemptAt: lastAttemptAt,
      now: at ?? now,
    );
  }

  test('checks every two minutes while open and online', () {
    expect(kUpdateCheckInterval, const Duration(minutes: 2));
    expect(kUpdateCacheTtl, kUpdateCheckInterval);
    expect(kUpdatePromptCooldown, const Duration(hours: 24));

    expect(allowed(), isTrue);
    expect(
      allowed(lastAttemptAt: now.subtract(const Duration(minutes: 1))),
      isFalse,
    );
    expect(
      allowed(lastAttemptAt: now.subtract(const Duration(minutes: 2))),
      isTrue,
    );
    expect(
      allowed(lastAttemptAt: now.subtract(const Duration(minutes: 5))),
      isTrue,
    );
  });

  test('respects the toggle, offline mode, F-Droid and lifecycle', () {
    expect(allowed(autoChecksEnabled: false), isFalse);
    expect(allowed(offline: true), isFalse);
    expect(allowed(fdroidBuild: true), isFalse);
    expect(allowed(appResumed: false), isFalse);
  });

  test('a clock moved backwards does not stall checks', () {
    expect(allowed(lastAttemptAt: now.add(const Duration(hours: 1))), isTrue);
  });

  test(
    'opening or resuming checks immediately instead of waiting 2 minutes',
    () {
      expect(kUpdateOpenDebounce, const Duration(seconds: 3));
      expect(openAllowed(), isTrue);
      expect(
        openAllowed(lastAttemptAt: now.subtract(const Duration(seconds: 10))),
        isTrue,
      );
      expect(
        openAllowed(lastAttemptAt: now.subtract(const Duration(minutes: 1))),
        isTrue,
      );
      expect(
        openAllowed(lastAttemptAt: now.subtract(const Duration(seconds: 2))),
        isFalse,
      );
      expect(
        openAllowed(lastAttemptAt: now.subtract(const Duration(seconds: 3))),
        isTrue,
      );
      expect(
        openAllowed(lastAttemptAt: now.add(const Duration(seconds: 30))),
        isTrue,
      );
    },
  );

  test(
    'open checks still respect toggle, offline mode, F-Droid, lifecycle',
    () {
      expect(openAllowed(autoChecksEnabled: false), isFalse);
      expect(openAllowed(offline: true), isFalse);
      expect(openAllowed(fdroidBuild: true), isFalse);
      expect(openAllowed(appResumed: false), isFalse);
    },
  );
}
