/// The lock of the evening chain and the look at tomorrow's
/// (`_lock_evening.py`, `_lock_tomorrow.py`), and which lock a run gets.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/evening.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_extras.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/lock_session.dart';
import 'package:leetcode_guard/guard/review_file_watch.dart';
import 'package:leetcode_guard/guard/tomorrow.dart';

/// How often the evening lock looks for its charge.
const creditPollInterval = Duration(seconds: 3);

/// The lock of a [kind] of run; [LockSession.arm] starts it. A preview shows
/// tomorrow whatever the kind.
LockSession sessionFor(
  RunKind kind,
  LockDeps deps,
  LockScreen screen, {
  required StudyMode Function(LockHost host) study,
  LockExtras extras = const LockExtras(),
}) {
  final run = RunState(demo: kind == RunKind.demo, started: deps.uptime());
  if (deps.preview) {
    return TomorrowSession(deps, run, screen, study: study, extras: extras);
  }
  if (kind == RunKind.evening) {
    return EveningSession(deps, run, screen, study: study, extras: extras);
  }
  return LockSession(deps, run, screen, study: study, extras: extras);
}

/// A lock that ends when the evening's rung is paid, or when the evening is
/// ended. Nothing else lifts it: closing on a free day or an outage would leave
/// the rung unpaid and the chain would start the lock again. Its window shows
/// [eveningStopCommand] as the way out of the last resort.
///
/// An outage is charged when the lock closes, not when it is found: a day has
/// one charge, so after that one no solve of the evening could pay the rung.
class EveningSession extends LockSession {
  /// [paid] answers whether today's charge is in the ledger.
  new(
    super.deps,
    super.run,
    super.screen, {
    required super.study,
    super.extras,
    bool Function()? paid,
  }) : _paid =
           paid ??
           (() => eveningPaid(
             deps.ledgerPath,
             keyFile: extras.keyFile,
             now: deps.now(),
           ));

  final bool Function() _paid;

  FileSignature? _seen;
  bool _looked = false;

  /// The outage to charge if the evening ends unpaid.
  ({Day day, String source})? _outage;

  @override
  bool get remembersStudy => false;

  @override
  void settle(String source) {
    guardLog('evening: $source is charged only if the evening ends unpaid');
    _outage = (day: Day.local(deps.now()), source: source);
  }

  @override
  Future<void> close() {
    if (_outage case (:final day, :final source)
        when !run.closed && !released && day == Day.local(deps.now())) {
      super.settle(source);
    }
    return super.close();
  }

  /// The form's charge pays nothing here.
  @override
  bool get offersEscape => false;

  @override
  void openEscape() {}

  @override
  bool get watchesMorning => false;

  @override
  bool mayRelease() {
    try {
      if (_paid()) return true;
      guardLog('evening: stand-down held; the leetcode rung is unpaid');
    } on Object catch (error, trace) {
      guardLog('evening: stand-down held; $error\n$trace');
    }
    return false;
  }

  @override
  Future<int> arm() {
    final over = super.arm();
    deps.after(creditPollInterval, _watch);
    return over;
  }

  /// Takes the window down once the charge lands, whoever wrote it.
  void _watch() {
    if (run.closed || released) return;
    try {
      final signature = fileSignature(deps.ledgerPath);
      if (!_looked || signature != _seen) {
        _looked = true;
        _seen = signature;
        if (_paid()) {
          unawaited(release(lastProbe));
          if (released) return;
          _looked = false;
        }
      }
    } on Object catch (error, trace) {
      guardLog('evening: the credit check failed: $error\n$trace');
      _looked = false;
    }
    deps.after(creditPollInterval, _watch);
  }

  /// Ends the evening: closes, and the exit code stops the chain.
  Future<void> endEvening() {
    guardLog('evening: ended from the lock window; the chain stops');
    if (!run.closed) exitCode = exitEndEvening;
    return close();
  }
}

/// Tomorrow's lock over the real ledger: read afresh at every check, closable,
/// and it never writes.
class TomorrowSession extends LockSession {
  /// Its dependencies must have `writeLedger` off and `preview` on.
  new(super.deps, super.run, super.screen, {required super.study, super.extras})
    : super(mirror: true);

  /// A study marker keyed to tomorrow would arm tomorrow's lock without a grab.
  @override
  bool get remembersStudy => false;

  @override
  List<String> get firstNotes => [tomorrowNote(deps.now())];
}
