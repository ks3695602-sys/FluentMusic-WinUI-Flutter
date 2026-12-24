/*
 *     Copyright (C) 2026 jaypakash sahu
 *
 *     FluentMusic is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 */

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/onboarding/welcome_state.dart';

void main() {
  test('fresh installs see the welcome setup', () {
    expect(shouldShowWelcome(completed: false, hasExistingData: false), isTrue);
  });

  test('completed installs never see the welcome setup again', () {
    expect(shouldShowWelcome(completed: true, hasExistingData: false), isFalse);
    expect(shouldShowWelcome(completed: true, hasExistingData: true), isFalse);
  });

  test('existing installs are excused even without a completion flag', () {
    expect(shouldShowWelcome(completed: false, hasExistingData: true), isFalse);
  });

  test('existing user data is detected from library lists or settings', () {
    expect(
      hasExistingUserData(
        settingsKeys: const <String>[],
        libraryLists: const <Object?>[<dynamic>[]],
      ),
      isFalse,
    );
    expect(
      hasExistingUserData(
        settingsKeys: const <String>['welcomeCompleted'],
        libraryLists: const <Object?>[<dynamic>[]],
      ),
      isFalse,
    );
    expect(
      hasExistingUserData(
        settingsKeys: const <String>['themeIndex'],
        libraryLists: const <Object?>[<dynamic>[]],
      ),
      isTrue,
    );
    expect(
      hasExistingUserData(
        settingsKeys: const <String>[],
        libraryLists: <Object?>[
          <dynamic>[],
          <dynamic>[
            <String, String>{'ytid': 'abc'},
          ],
        ],
      ),
      isTrue,
    );
  });
}
