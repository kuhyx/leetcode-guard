/// Keeps the phone in this app: Android's lock task mode, through
/// MainActivity. focus-owner decides which apps may (`lock_task_packages`).
library;

import 'package:flutter/services.dart';

/// MainActivity's `hold` and `release` methods.
const kHoldChannel = MethodChannel('com.kuhy.leetcode_guard/hold');

/// Holds the phone's screen on this app, or says that it cannot.
class ScreenHold {
  /// Creates the hold.
  const new();

  /// Holds the screen. True only if Android says it is held now; false when
  /// focus-owner does not list this app. Safe to call again while held.
  Future<bool> hold() => _ask('hold');

  /// Gives the phone back. True when nothing is held any more.
  Future<bool> release() => _ask('release');

  Future<bool> _ask(String method) async {
    try {
      return await kHoldChannel.invokeMethod<bool>(method) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
