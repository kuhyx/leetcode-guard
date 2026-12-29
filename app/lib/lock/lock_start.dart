/// Puts the lock's window, its hold on the screen, its turn among the other
/// lockers, study mode and the rules together.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/evening.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/focus_sight.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_extras.dart';
import 'package:leetcode_guard/guard/lock_kinds.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/lock_session.dart';
import 'package:leetcode_guard/guard/lock_step_back.dart';
import 'package:leetcode_guard/guard/lock_study.dart';
import 'package:leetcode_guard/guard/lock_turn.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/solve_steps.dart';
import 'package:leetcode_guard/guard/step_file.dart';
import 'package:leetcode_guard/guard/study_restart.dart';
import 'package:leetcode_guard/guard/view_types.dart';
import 'package:leetcode_guard/hold/i3_scene.dart';
import 'package:leetcode_guard/lock/lock_guard.dart';
import 'package:leetcode_guard/lock/lock_window.dart';
import 'package:leetcode_guard/lock/vt_switch.dart';
import 'package:leetcode_guard/lock/x_screen.dart';

/// Makes the claim of a lock that is [real], or of a demo.
typedef MakeArbiter = Arbiter Function({required bool real});

/// The claim on the real screen: a demo says that it holds only itself, so no
/// real lock waits for it as for an equal.
Arbiter ownArbiter({required bool real}) => Arbiter(
  'leetcode_guard',
  rankLeetcodeGuard,
  grab: real ? 'global' : 'local',
  disableVt: real,
);

/// Opens one lock.
class LockStart {
  /// [screen] is asked for once the window is there; [onWindow] draws it.
  new({
    required this.screen,
    required this.files,
    required this.curriculum,
    required this.keyFile,
    required this.sync,
    required this.push,
    required this.scene,
    required this.stop,
    required this.onWindow,
    this.arbiter = ownArbiter,
    this.vt = VtSwitch.new,
    this.which = findProgram,
    this.marker,
    this.timing = const QueueTiming(),
    this.repeat = Timer.periodic,
  });

  /// The X server.
  final XScreen Function() screen;

  /// The guard's files.
  final GuardFiles files;

  /// The path of the shipped `curriculum.json`.
  final String curriculum;

  /// The ledger's key file.
  final String keyFile;

  /// Swaps the ledger at a path with the other PCs.
  final Future<void> Function(String ledgerPath) sync;

  /// Asks for a push of the ledger at a path to the phone.
  final Future<void> Function(String ledgerPath) push;

  /// Reads the windows of i3, without `I3SOCK` in its environment.
  final Future<I3Scene> Function() scene;

  /// One event for each request to end: SIGTERM, SIGINT.
  final Stream<void> stop;

  /// Gets the window before anything is on the screen.
  final void Function(LockWindow window) onWindow;

  /// Makes the claim.
  final MakeArbiter arbiter;

  /// Makes the switch of the text consoles.
  final VtSwitch Function() vt;

  /// Finds the browser and the tutor.
  final Which which;

  /// The restart memory of study mode; null is the real one.
  final StudyMarker? marker;

  /// The times of the wait for the turn.
  final QueueTiming timing;

  /// Starts what repeats.
  final Repeat repeat;

  /// The window; null before [show]. An error handler marks failures on it.
  LockWindow? window;

  /// Shows the lock until it lets go, and gives everything back. Its exit
  /// code: the `showLock` of a run.
  Future<int> show(LockDeps deps, RunKind kind) async {
    final real = kind != RunKind.demo && !deps.preview;
    final claim = arbiter(real: real);
    final x = screen();
    final window = this.window = LockWindow(
      screen: x,
      guard: (onMonitors) => LockGuard(
        screen: x,
        vt: vt(),
        onMonitors: onMonitors,
        onGrab: claim.setGrabHeld,
        real: real,
        repeat: repeat,
      ),
      onClosed: claim.release,
      now: deps.now,
    );
    late final LockSession session;
    session = sessionFor(
      kind,
      deps,
      window,
      study: (host) => LockStudy(
        host,
        marker: marker,
        which: which,
        look: FocusSight(
          scene: scene,
          otherLock: () => outranking(claim).isNotEmpty,
          held: () => deps.hold?.active ?? false,
        ).look,
      ),
      extras: LockExtras(
        curriculum: curriculum,
        keyFile: keyFile,
        onWrite: () => background('the push', () => push(deps.ledgerPath)),
        sync: () => sync(deps.ledgerPath),
        takeTurn: ({required wait}) async {
          await _queue(claim, wait: wait);
          if (session.run.closed) return;
          window.paint(session.model);
          // Study mode was on before a restart: the exercise is still open.
          if (!deps.resumeStudy) unawaited(window.resume());
        },
      ),
    );
    window.hooks = _hooks(
      session,
      deps,
      kind,
      real: real,
      // A demo or a preview must not tick his real steps.
      ticks: real ? FileStepTicks(files.solveSteps) : MemoryStepTicks(),
    );
    onWindow(window);
    final stopping = stop.listen((_) => unawaited(session.close()));
    final stepBack = StepBack(
      claim,
      armed: () => window.guard.armed,
      hide: () => window.suspend(held: true),
      rearm: window.resume,
    );
    final looks = repeat(stepBackPause, (_) => unawaited(stepBack.tick()));
    // The step back stops with the window, or it could bring the lock back.
    unawaited(window.closed.then((_) => looks.cancel()));
    final code = await session.arm();
    await window.closed;
    await stopping.cancel();
    return code;
  }

  /// Waits behind the stronger lockers. A failure must not leave the screen
  /// open: locking over another locker is better than not locking.
  Future<void> _queue(Arbiter claim, {required bool wait}) async {
    try {
      claim.publish();
      if (wait) await waitForTurn(claim, timing: timing);
      claim.acquireHolder();
    } on Object catch (error, trace) {
      guardLog('could not wait for the turn; locking now: $error\n$trace');
    }
  }

  static WindowHooks _hooks(
    LockSession session,
    LockDeps deps,
    RunKind kind, {
    required bool real,
    required StepTicks ticks,
  }) {
    final study = session.study;
    return WindowHooks(
      view: ViewHooks(
        onOpen: (url) => background('opening', () => study.openProblem(url)),
        onLearn: (route) =>
            background('the tutor', () => study.openLearn(route)),
        onRework: (slug) =>
            background('the rework', () => study.openRework(slug)),
        onReveal: session.onReveal,
        onEscape: session.openEscape,
        ticks: ticks,
      ),
      onBack: () => background('going back', study.backToLock),
      onTab: deps.hold?.turnTab,
      onClose: real ? null : () => unawaited(session.close()),
      onEndEvening: session is EveningSession
          ? () => unawaited(session.endEvening())
          : null,
      stop: kind == RunKind.evening
          ? eveningStopCommand
          : const WindowHooks().stop,
    );
  }
}
