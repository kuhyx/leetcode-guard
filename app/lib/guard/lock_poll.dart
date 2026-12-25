/// Runs the solve check again and again (`_poller.py`), and never stops
/// looking: a dead loop is a lock that cannot see the solve that releases it.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/launch_watch.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/review_file_watch.dart';

/// How the check has been going.
class PollState {
  /// Checks recorded.
  int ticks = 0;

  /// Checks without a usable answer since the last usable one.
  int consecutiveUnverifiable = 0;

  /// Folds one outcome in.
  void record({required bool usable}) {
    ticks++;
    consecutiveUnverifiable = usable ? 0 : consecutiveUnverifiable + 1;
  }
}

/// A periodic check: one at a time, the next one [interval] after the result
/// of the last was handled.
class Poller<R extends Object> {
  /// [work] asks; [onResult] takes the answer, null when [work] threw.
  new({
    required this.work,
    required this.onResult,
    required this.interval,
    required this.after,
    this.onWatch,
  });

  /// The check.
  final Future<R> Function() work;

  /// Handles one result.
  final FutureOr<void> Function(R? result) onResult;

  /// The gap between two checks.
  final Duration interval;

  /// Runs something later.
  final After after;

  /// Asked every [watchStep]; true brings the next check forward.
  final bool Function()? onWatch;

  /// How it has been going.
  final PollState state = PollState();

  /// Whether the result being handled was asked for by [poke]. Such a check
  /// must not count towards blind time: forged pokes would buy the way out.
  bool lastWasPoke = false;

  /// Whether [stop] was called.
  bool stopped = false;

  /// A tick is scheduled and no check is running.
  bool _idle = false;
  bool _poked = false;

  /// [After] cannot cancel, so a tick that was overtaken is told apart by this.
  int _generation = 0;

  /// Checks at once, and starts watching.
  void start() {
    stopped = false;
    unawaited(_tick(poked: false));
    if (onWatch != null) after(watchStep, _watch);
  }

  /// Asks for a check as soon as none is running. Pokes made while one runs
  /// collapse into a single check.
  void poke() {
    if (stopped) return;
    if (_idle) {
      unawaited(_tick(poked: true));
    } else {
      _poked = true;
    }
  }

  /// Ends the loop. Safe to call twice.
  void stop() {
    stopped = true;
    _idle = false;
    _generation++;
  }

  void _watch() {
    if (stopped) return;
    try {
      if (onWatch!()) poke();
    } on Object catch (error, trace) {
      guardLog('the poll watch raised: $error\n$trace');
    }
    after(watchStep, _watch);
  }

  Future<void> _tick({required bool poked}) async {
    if (stopped) return;
    _idle = false;
    _poked = false;
    _generation++;
    R? result;
    try {
      result = await work();
    } on Object catch (error, trace) {
      guardLog(
        'the solve check raised; treating it as unverifiable: $error\n$trace',
      );
    }
    if (stopped) return;
    lastWasPoke = poked;
    try {
      await onResult(result);
    } on Object catch (error, trace) {
      guardLog('the poll result handler raised: $error\n$trace');
    }
    if (stopped) return;
    final again = _poked;
    _poked = false;
    _idle = !again;
    final generation = ++_generation;
    after(again ? Duration.zero : interval, () {
      if (generation == _generation) unawaited(_tick(poked: again));
    });
  }
}
