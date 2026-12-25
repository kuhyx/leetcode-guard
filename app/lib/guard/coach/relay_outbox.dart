/// The phone mirror's writes, in order, in their own loop
/// (`leetcode_coach/relay/outbox.py`).
///
/// A hanging Firebase must never stall the desktop: the lane only *enqueues*
/// (chat lines, `state`, the heartbeat, a result) and this outbox writes them,
/// in the contract's order. `state` and the heartbeat keep only their latest
/// value; results and chat lines are never dropped. A failed write stays at the
/// front and is retried after a backoff; nothing behind it overtakes it.
library;

import 'dart:async';
import 'dart:collection';

import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:leetcode_guard/guard/coach/relay_stop.dart';
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;

/// The pauses after one, two, ... failed writes.
const List<double> outboxBackoffS = [1, 2, 5, 10, 30];

/// How long an idle loop sleeps before it looks at the stop signal.
const Duration outboxIdle = Duration(milliseconds: 500);

/// One pending write.
class Write {
  /// A write.
  const new(this.what, this.run, [this.latest]);

  /// What it is, for the log.
  final String what;

  /// Does it.
  final Future<void> Function() run;

  /// A key whose older pending writes this one replaces (state, heartbeat).
  final String? latest;
}

/// An ordered queue of RTDB writes and the loop that drains it.
class Outbox {
  final Queue<Write> _writes = Queue<Write>();
  final Wakeup _wake = Wakeup();
  Future<bool>? _draining;

  /// Queues one write (replacing a waiting one with the same [latest]).
  void put(String what, Future<void> Function() run, {String? latest}) {
    if (latest != null) _writes.removeWhere((w) => w.latest == latest);
    _writes.add(Write(what, run, latest));
    _wake.notify();
  }

  /// What is still waiting, in order.
  List<String> pending() => [for (final w in _writes) w.what];

  /// Writes everything waiting; false at the first failure (it stays first).
  ///
  /// A call during another one gets that one's answer: two at once would
  /// reorder the writes.
  Future<bool> drain() =>
      _draining ??= _drain().whenComplete(() => _draining = null);

  Future<bool> _drain() async {
    while (_writes.isNotEmpty) {
      final write = _writes.removeFirst();
      try {
        await write.run();
      } on RtdbError catch (error) {
        guardLog('RTDB ${write.what} failed: $error');
        final newer =
            write.latest != null &&
            _writes.any((w) => w.latest == write.latest);
        if (!newer) _writes.addFirst(write);
        return false;
      }
    }
    return true;
  }

  /// Drains until [stop] is set, backing off after a failed write.
  Future<void> run(
    StopSignal stop, {
    Future<void> Function(double seconds)? wait,
  }) async {
    final pause = wait ?? (s) => stop.wait(durationOfSeconds(s));
    var failures = 0;
    while (!stop.isSet) {
      if (_writes.isEmpty) {
        await _wake.wait(outboxIdle);
        continue;
      }
      if (await drain()) {
        failures = 0;
        continue;
      }
      await pause(outboxBackoffS[failures.clamp(0, outboxBackoffS.length - 1)]);
      failures++;
    }
  }

  /// Lets a waiting [run] notice its stop signal at once.
  void wake() => _wake.notify();
}
