import 'dart:async';

import 'package:leetcode_guard/src/hold/screen_hold.dart';

/// A phone that is held or not, and counts what it was asked.
class FakeScreenHold implements ScreenHold {
  /// Whether Android lets this app hold the screen.
  bool allowed = true;

  /// Whether the phone is held now.
  bool on = false;

  /// While set, `hold` waits for it.
  Completer<void>? slow;

  @override
  Future<bool> hold() async {
    await slow?.future;
    return on = allowed;
  }

  @override
  Future<bool> release() async {
    on = false;
    return true;
  }
}
