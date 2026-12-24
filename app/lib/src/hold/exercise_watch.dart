/// When a problem on the phone holds the screen, and when it lets go.
///
/// It holds only after LeetCode has said what is solved already, so a page
/// that never loads or a dead login never holds anything. It lets go when a
/// new solve shows up, when LeetCode stops answering for [kMaxSilent] checks,
/// or when kuhy asks for it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:leetcode_guard/src/hold/screen_hold.dart';

/// The time between two checks.
const kProbeEvery = Duration(seconds: 15);

/// How many checks in a row may stay without a reply: 5 minutes' worth. With
/// no network nobody can solve anything, so the phone goes back to him.
const kMaxSilent = 20;

/// What the screen is doing.
enum HoldPhase {
  /// LeetCode has not said yet what is solved.
  waiting,

  /// The phone stays in this app.
  held,

  /// Android does not let this app hold the screen.
  refused,

  /// A new solve landed.
  solved,

  /// Let go without a solve.
  released,
}

/// Follows one problem page from its first check to its end.
class ExerciseWatch extends ChangeNotifier {
  /// Creates the watch over [hold].
  new({this.hold = const ScreenHold()});

  /// The phone's screen.
  final ScreenHold hold;

  HoldPhase _phase = HoldPhase.waiting;
  Set<String>? _before;
  int _silent = 0;

  /// What the screen is doing now.
  HoldPhase get phase => _phase;

  /// Whether the way out of the page is shut.
  bool get held => _phase == HoldPhase.held;

  /// Whether there is nothing left to check.
  bool get over => _phase == HoldPhase.solved || _phase == HoldPhase.released;

  /// A check went out. Its reply, if any, comes to [answered].
  Future<void> asked() async {
    if (over) return;
    _silent++;
    if (held && _silent > kMaxSilent) await letGo();
  }

  /// LeetCode replied with the solved [ids]; null: it could not say.
  Future<void> answered(Set<String>? ids) async {
    if (ids == null || over) return;
    _silent = 0;
    final before = _before ??= ids;
    if (ids.difference(before).isNotEmpty) {
      await _end(HoldPhase.solved);
      return;
    }
    // Asked again on each check: Android may have dropped the hold.
    final holds = await hold.hold();
    if (over) {
      // It ended while Android was still busy with the hold.
      await hold.release();
      return;
    }
    _enter(holds ? HoldPhase.held : HoldPhase.refused);
  }

  /// The way out that needs no solve.
  Future<void> letGo() async {
    if (!over) await _end(HoldPhase.released);
  }

  /// The page is gone: so is the hold.
  @override
  void dispose() {
    if (!over) {
      _phase = HoldPhase.released;
      unawaited(hold.release());
    }
    super.dispose();
  }

  Future<void> _end(HoldPhase phase) async {
    _enter(phase);
    await hold.release();
  }

  void _enter(HoldPhase next) {
    if (next == _phase) return;
    _phase = next;
    notifyListeners();
  }
}
