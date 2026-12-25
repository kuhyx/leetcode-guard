/// The ways out other than a solve (`_lock_release.py`).
///
/// Each settles today with a charge at full cost, so the balance may go below
/// zero: a forgiven day is not a free one.
library;

import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:leetcode_guard/guard/network_incident.dart';

/// The two forms, and what an outage of LeetCode leads to.
class WaysOut {
  /// Reads both histories. [settle] marks today as paid by a source, [release]
  /// lets go; [blind] is how long LeetCode has not answered.
  new(
    this.deps,
    this.run,
    this.screen, {
    required this.blind,
    required this.settle,
    required this.release,
  }) : kit = EscapeKit(
         ordinary: EscapeTracker(guardEscape, deps.escapePath, deps.key),
         incidents: EscapeTracker(incidentEscape, deps.incidentPath, deps.key),
       );

  /// What the lock is given.
  final LockDeps deps;

  /// This run.
  final RunState run;

  /// The window, which has the forms.
  final LockScreen screen;

  /// How long every check in a row has failed.
  final Duration Function() blind;

  /// Marks today as paid.
  final void Function(String source) settle;

  /// Shows the unlocked screen and lets go.
  final void Function() release;

  /// The histories of both forms.
  final EscapeKit kit;

  /// The outage being ridden out.
  final OutageState outage = OutageState();

  /// Whether it is time to find out why there is no answer.
  bool get blindLongEnough => blind().inSeconds >= unverifiableHatchSeconds;

  /// Finds out once per outage whose fault it is. LeetCode's own unlocks; this
  /// machine's unlocks by a written account, after a wait.
  Future<void> handleOutage() async {
    if (outage.diagnosis != null) return;
    final NetworkDiagnosis found;
    try {
      found = await deps.diagnose();
    } on Object catch (error, trace) {
      guardLog(
        'could not find out why LeetCode is silent; the next check tries '
        'again: $error\n$trace',
      );
      return;
    }
    if (run.closed) return;
    outage.diagnosis = found;
    final policy = decidePolicy(
      found,
      lockoutSeconds: () =>
          kit.incidents.waitSeconds(today: utcDay(deps.now())),
    );
    outage.note = policy.message;
    if (policy.unlockNow) {
      _leave(Source.outage);
    } else if (policy.requireForm) {
      // The screen promises that the account unlocks. Without this a machine
      // that is offline has no way out once the ordinary form is used up.
      outage
        ..policy = policy
        ..since = deps.uptime();
    }
  }

  /// Forgets the outage: LeetCode answers again.
  void clearOutage() {
    if (outage.diagnosis == null) return;
    guardLog('LeetCode is reachable again -- clearing the outage banner');
    outage.clear();
  }

  /// Whether the account of the outage may be written now.
  bool get incidentFormDue => switch (outage) {
    OutageState(:final policy?, :final since?) =>
      deps.uptime() - since >= Duration(seconds: policy.waitSeconds),
    _ => false,
  };

  /// Whether the window shows the way to a form. The account of an outage does
  /// not use up the ordinary budget, nor does that budget refuse it.
  bool get offered =>
      incidentFormDue ||
      kit.ordinary.offered(
        today: utcDay(deps.now()),
        elapsedSeconds: _seconds(deps.uptime() - run.started),
        unverifiableSeconds: _seconds(blind()),
      );

  static double _seconds(Duration time) =>
      time.inMicroseconds / Duration.microsecondsPerSecond;

  /// Opens the form that applies now, unless one is open.
  void open() {
    if (screen.formOpen) return;
    if (incidentFormDue) {
      screen.openForm(kit.incidents, (reason) {
        guardLog('unlocking via a recorded network incident: $reason');
        _leave(Source.networkIncident);
      });
    } else {
      screen.openForm(kit.ordinary, (reason) {
        guardLog('unlocking via the escape hatch: $reason');
        _leave(Source.escape);
      });
    }
  }

  void _leave(String source) {
    settle(source);
    release();
  }
}
