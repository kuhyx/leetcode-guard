/// The lock from its window's opening to its release (`_lock.py`,
/// `_lock_poll.py`).
///
/// Two mistakes matter here: a window that nothing closes, and a day that is
/// let go for free. So whatever fails on the way out is logged and passed
/// over, and only the gate's verdict or a settled day leads there.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_carrot.dart';
import 'package:leetcode_guard/guard/lock_extras.dart';
import 'package:leetcode_guard/guard/lock_face.dart';
import 'package:leetcode_guard/guard/lock_nudge.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/lock_phase.dart';
import 'package:leetcode_guard/guard/lock_poll.dart';
import 'package:leetcode_guard/guard/lock_work.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';

/// How long the unlocked screen stays.
const unlockLinger = Duration(seconds: 3);

/// One run of the lock.
class LockSession extends LockFace {
  /// Reads the ledger and builds the first screen; [arm] does the rest.
  /// [study] makes the study mode of this lock.
  new(
    super.deps,
    super.run,
    super.screen, {
    required StudyMode Function(LockHost host) study,
    this.extras = const LockExtras(),
    bool mirror = false,
  }) : super(
         work: LockWork(
           deps,
           run,
           curriculum: extras.curriculum,
           onWrite: extras.onWrite,
           mirror: mirror,
         ),
         phases: PhaseReader(
           deps,
           demo: run.demo && !deps.preview,
           environment: extras.environment,
           which: extras.which,
         ),
       ) {
    work.seed();
    phases.refresh();
    model = build(lastProbe);
    this.study = study(this);
    reveal.show(unitRows(model, changed: true));
  }

  /// What it reaches outside.
  final LockExtras extras;

  /// Asks LeetCode again and again.
  late final Poller<(SolveProbe, PolledWork)> poller = Poller(
    work: _poll,
    onResult: _onPoll,
    interval: run.interval,
    after: deps.after,
    onWatch: phases.fileWatch.step,
  );

  /// The browser's bell.
  late final Nudges nudges = Nudges(
    deps,
    run,
    check: poller.poke,
    onChange: () => study.refreshStrip(),
  );

  late final Carrot _carrot = Carrot(
    deps,
    run,
    onReason: (why) => background('standing down', () async {
      await release(lastProbe);
      say(why);
    }),
    defer: extras.morning,
  );

  /// What the process ends with.
  int exitCode = 0;

  final Completer<int> _done = Completer();

  @override
  Duration get blind => run.interval * poller.state.consecutiveUnverifiable;

  @override
  bool get verifying => nudges.verifying;

  @override
  bool get bellDown => nudges.down;

  /// Whether the morning session may stand it down.
  bool get watchesMorning => true;

  /// Whether an unlocked day lets go.
  bool mayRelease() => true;

  /// Takes the screen and starts watching. The answer comes when the lock has
  /// let go: the exit code.
  Future<int> arm() async {
    try {
      await extras.takeTurn?.call(wait: deps.waitTurn);
    } on Object catch (error, trace) {
      // Locking over another locker is better than not locking.
      guardLog('could not wait for the turn; locking now: $error\n$trace');
    }
    if (run.closed) return await _done.future;
    screen.paint(model);
    poller.start();
    background('the browser bell', nudges.start);
    if (watchesMorning) _carrot.start();
    if (deps.resumeStudy) {
      background('coming back to study mode', study.resumeAfterRestart);
    }
    return await _done.future;
  }

  Future<(SolveProbe, PolledWork)> _poll() async {
    final probe = await work.check();
    return (
      probe,
      released || run.closed ? const PolledWork() : work.prepare(probe, phases),
    );
  }

  Future<void> _onPoll((SolveProbe, PolledWork)? result) async {
    if (result == null || released || run.closed) return;
    try {
      final (probe, polled) = result;
      if (probe.usable || !poller.lastWasPoke) {
        // A failed extra check is not blind time: a burst of them would buy
        // the way out in seconds.
        poller.state.record(usable: probe.usable);
      }
      if (probe.usable) {
        ways.clearOutage();
      } else if (ways.blindLongEnough) {
        await ways.handleOutage();
        if (released || run.closed) return;
      }
      if (polled.gained) nudges.endBurst();
      final verdict = work.standing ?? work.decideAndWrite();
      if (!verdict.state.locked) {
        // Not awaited: the poll must go on whatever study mode does.
        unawaited(release(probe));
        return;
      }
      lastProbe = probe;
      repaint(
        read: polled.phase,
        counts: identical(verdict, polled.decision) ? polled.counts : null,
      );
    } on Object catch (error, trace) {
      failed(error, trace);
    }
  }

  /// Only the first call that [mayRelease] counts.
  @override
  Future<void> release(SolveProbe probe) async {
    if (released || run.closed || !mayRelease()) return;
    released = true;
    // First, or the good news is painted on a hidden window.
    await bounded(deps.after, 'putting the lock back', study.backToLock);
    if (run.closed) return;
    try {
      paint(probe);
    } on Object catch (error, trace) {
      failed(error, trace);
    }
    deps.after(unlockLinger, () => unawaited(close()));
  }

  /// Lets go now, on every way out. A second call does nothing.
  Future<void> close() async {
    if (run.closed) return;
    run.closed = true;
    poller.stop();
    _carrot.stop();
    background('closing the bell', nudges.stop);
    await bounded(deps.after, 'ending study mode', study.windDown);
    try {
      screen.close();
      if (deps.writeLedger && deps.syncOnClose) await extras.sync?.call();
    } on Object catch (error, trace) {
      guardLog('the lock closed with a failure: $error\n$trace');
    } finally {
      _done.complete(exitCode);
    }
  }

  /// Opens the form that applies now.
  void openEscape() => ways.open();

  /// The list was scrolled to [depth] rows.
  void onReveal(int depth) => reveal.show(depth);
}
