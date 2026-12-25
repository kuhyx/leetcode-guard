/// Too long away from the exercise locks again (`_study_leash.py`).
library;

import 'dart:async';
import 'dart:math';

import 'package:leetcode_guard/guard/focus_sight.dart';
import 'package:leetcode_guard/guard/launch_watch.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// Time the browser gets to show up after Open, in seconds.
const launchSeconds = 20.0;

/// Time away that locks again, in seconds.
const awayLimitSeconds = 20.0;

/// How much of the time away one second on the exercise pays back.
const awayRefill = 0.25;

/// One tick counts at most this much, so a stall or a suspend is not time away.
const _maxStepSeconds = 2.0;

/// How often the focus is looked at.
const leashTick = Duration(seconds: 1);

/// Counts time away from the exercise.
class AwayBudget {
  /// Seconds away that are not paid back yet.
  double away = 0;

  double _launching = 0;

  /// Open was pressed: allow a launch. Time already spent away stays.
  void opened() => _launching = launchSeconds;

  /// Counts [seconds] of [sight]; whether the time away has run out.
  bool spend(Sight sight, double seconds) {
    final step = min(seconds, _maxStepSeconds);
    if (sight == Sight.onTask) {
      _launching = 0;
      away = max(0, away - step * awayRefill);
    } else if (sight == Sight.away) {
      if (_launching > 0) {
        _launching -= step;
      } else {
        away += step;
      }
    }
    return away >= awayLimitSeconds;
  }
}

/// Runs the budget while study mode is on.
class StudyLeash {
  /// Looks with [look] every [leashTick] and calls [onLost] when the time away
  /// has run out. Never runs in a [demo].
  new({
    required this.after,
    required this.uptime,
    required this.look,
    required this.onLost,
    required this.demo,
  });

  /// Runs the next tick.
  final After after;

  /// Time that never jumps.
  final Duration Function() uptime;

  /// One look at the focus.
  final Future<Sight> Function() look;

  /// Puts the lock back.
  final void Function() onLost;

  /// Whether nothing is at stake.
  final bool demo;

  /// What was spent; it outlives [stop].
  final budget = AwayBudget();

  int _run = 0;
  bool _running = false;
  bool _looking = false;
  Sight _sight = Sight.unknown;
  Duration _last = Duration.zero;

  /// Open was pressed, or a restart resumed study.
  void start() {
    if (demo) return;
    budget.opened();
    if (_running) return;
    _running = true;
    _last = uptime();
    _sight = Sight.unknown;
    _lookAgain(_run);
    _schedule(_run);
  }

  /// Study mode ended. A second call does nothing.
  void stop() {
    _run++;
    _running = false;
    _looking = false;
  }

  void _schedule(int run) => after(leashTick, () => _tick(run));

  void _lookAgain(int run) {
    _looking = true;
    unawaited(
      look().then(
        (sight) {
          if (run != _run) return;
          _sight = sight;
          _looking = false;
        },
        onError: (Object error) {
          guardLog('cannot check the focused window: $error');
          if (run == _run) _looking = false;
        },
      ),
    );
  }

  void _tick(int run) {
    if (run != _run) return;
    final now = uptime();
    final step = (now - _last).inMicroseconds / Duration.microsecondsPerSecond;
    _last = now;
    // A look that has not come back says nothing.
    final sight = _looking ? Sight.unknown : _sight;
    if (budget.spend(sight, step)) {
      guardLog('the exercise was left for too long; locking again');
      // Not zero: right after a relock there is little left to wander with.
      budget.away = awayLimitSeconds / 2;
      stop();
      onLost();
      return;
    }
    if (!_looking) {
      _sight = Sight.unknown;
      _lookAgain(run);
    }
    _schedule(run);
  }
}
