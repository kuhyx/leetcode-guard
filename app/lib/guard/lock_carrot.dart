/// Takes a lock down when the morning session's file lands after it went up
/// (`_lock_carrot.py`). It is a deferral, not a solve: no ledger row.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/deferral.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';

/// The gap between two looks.
const carrotInterval = Duration(seconds: 15);

/// Whether a morning session can be earned at [now], in local time. wake-alarm
/// owns the exact limits; outside this the file is not even opened.
bool inCarrotWindow(DateTime now) {
  final hour = now.toLocal().hour;
  return hour >= 5 && hour < 11;
}

/// Why the morning session means no lock at a moment; null when it does not.
typedef MorningCheck = Future<String?> Function(DateTime now);

/// Looks for the morning session while the lock is up.
class Carrot {
  /// [onReason] is told why the lock stands down, once. [defer] reads the
  /// signed file, through the reader the arming run uses.
  new(this.deps, this.run, {required this.onReason, MorningCheck? defer})
    : _defer =
          defer ??
          ((now) => deferForMorning(
            deps.files.wakeAlarm('morning_session.json'),
            key: deps.key,
            clock: () => now,
          ));

  /// What the lock is given.
  final LockDeps deps;

  /// This run.
  final RunState run;

  /// Stands the lock down.
  final void Function(String why) onReason;

  final MorningCheck _defer;
  bool _stopped = false;

  /// Begins looking; a demo never reads it.
  void start() {
    if (!run.demo) deps.after(carrotInterval, _tick);
  }

  /// Ends it. Safe to call twice.
  void stop() => _stopped = true;

  Future<void> _tick() async {
    if (_stopped || run.closed) return;
    // First, so that no failure below can end the watch.
    deps.after(carrotInterval, _tick);
    try {
      final now = deps.now();
      if (!inCarrotWindow(now)) return;
      final why = await _defer(now);
      if (why == null || _stopped || run.closed) return;
      guardLog('standing the armed lock down: $why');
      stop();
      onReason(why);
    } on Object catch (error, trace) {
      guardLog(
        'could not read the morning session; the lock stays up and this check '
        'retries in ${carrotInterval.inSeconds} s: $error\n$trace',
      );
    }
  }
}
