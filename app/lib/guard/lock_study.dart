/// Study mode: the lock stands down so that a problem or the tutor can be
/// worked in (`_lock_study.py`, `_lock_open.py`, `_lock_learn.py`).
library;

import 'dart:async';

import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/focus_sight.dart';
import 'package:leetcode_guard/guard/launch_watch.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/study_restart.dart';
import 'package:leetcode_guard/guard/study_session.dart';
import 'package:leetcode_guard/guard/tutor_task.dart';
import 'package:leetcode_guard/guard/view_phase.dart';

/// [StudyMode] of one lock.
///
/// Every call and every watch runs one after another: the screen is never
/// taken down and put back at the same time.
class LockStudy implements StudyMode {
  /// Over [host]; [look] is one look at the focus. The rest finds and starts
  /// programs.
  new(
    this.host, {
    required Future<Sight> Function() look,
    StudyMarker? marker,
    this.spawn = startInOwnSession,
    this.which = findProgram,
    this.environment,
  }) {
    session = StudySession(
      host,
      look: look,
      marker: marker,
      onLost: () => unawaited(backToLock()),
    );
  }

  /// The lock.
  final LockHost host;

  /// Starts the browser and the tutor.
  final Launcher spawn;

  /// Finds a program.
  final Which which;

  /// Where the tutor is looked for; null is this process's environment.
  final Map<String, String>? environment;

  /// The screen being down or not.
  late final StudySession session;

  Future<void> _last = Future.value();
  bool _down = false;

  /// Runs [body] after what is already running; [whenDown] once the lock is
  /// closing.
  Future<T> _queued<T>(Future<T> Function() body, T whenDown) {
    final next = _last.then((_) async => _down ? whenDown : await body());
    _last = next.then<void>(
      (_) {},
      onError: (Object error, StackTrace trace) =>
          guardLog('study mode failed: $error\n$trace'),
    );
    return next;
  }

  @override
  bool get active => session.active;

  @override
  Future<void> openProblem(String url) => _queued<void>(() async {
    if (isReviewRoute(url)) {
      // The review row: the tutor, not a browser.
      if (!await _learn(url)) host.fallOpenReview();
      return;
    }
    if (findOpener(which: which) == null) {
      host.say('no browser launcher found', url: url);
      return;
    }
    await _enterHeld((hold) => hold.start(url), () => _openPage(url));
  }, null);

  @override
  Future<bool> openLearn(String route) => _queued(() => _learn(route), true);

  @override
  Future<void> openRework(String slug) => _queued<void>(() async {
    // Read now, not when the row was built.
    final target = host.model.screen.rework;
    if (target == null || slug.isEmpty) {
      guardLog('rework "$slug" pressed off the problems; ignored');
      return;
    }
    await _learn(reworkRoute(target, slug));
  }, null);

  @override
  Future<bool> backToLock() => _queued(session.backToLock, false);

  @override
  void refreshStrip([({int hollow, int? filled})? counts]) =>
      session.strip.refresh(counts);

  @override
  Future<void> returnWhenLearnt() => _queued<void>(() async {
    final hold = host.deps.hold;
    final task = hold?.task;
    if (hold == null || task == null || !hold.active) return;
    if (!taskDone(task, host.model.screen, host.review)) return;
    guardLog('the tutor is done with ${task.unit}; back to the lock');
    await session.backToLock();
  }, null);

  @override
  Future<bool> resumeAfterRestart() => _queued(() async {
    guardLog('study mode was running before this restart; resuming it');
    // The browser he was solving in is still open.
    await session.enter(() async => true, held: false);
    if (session.active) return true;
    // Never leave a surface up without the input.
    await host.screen.resume();
    return false;
  }, false);

  @override
  Future<void> windDown() => _queued<void>(() async {
    await session.windDown();
    _down = true;
  }, null);

  /// Enters study mode on what [start] holds on the screen, or on [plain]
  /// without a hold. [plain] also answers a hold that does not start or ends
  /// by itself: its window may never have opened.
  Future<void> _enterHeld(
    Future<Child?> Function(ScreenHold) start,
    Future<bool> Function() plain,
  ) async {
    final hold = host.run.demo ? null : host.deps.hold;
    if (hold == null || !await hold.ready()) {
      await session.enter(plain, held: false);
      return;
    }
    Future<bool> unheld() async {
      await session.unhold();
      return await plain();
    }

    await session.enter(() async {
      final child = await start(hold);
      if (child == null) return await unheld();
      watchExit(
        host.deps.after,
        child,
        (status) => unawaited(
          _queued<void>(() async {
            // Stopped on purpose, or a newer hold is in charge.
            if (!identical(hold.process, child)) return;
            guardLog('the held screen ended with $status; going on plain');
            await hold.giveUp();
            if (!await unheld()) await session.backToLock();
          }, null),
        ),
      );
      return true;
    }, held: true);
  }

  Future<bool> _openPage(String url) async {
    final result = await launch(url, spawn: spawn, which: which);
    if (!result.ok) {
      host.say('could not open a browser (${result.reason})', url: url);
    }
    return result.ok;
  }

  /// False when the tutor's launcher is missing or did not start.
  Future<bool> _learn(String route) async {
    final files = host.deps.files;
    if (findTutor(files, which: which, environment: environment) == null) {
      final reason = tutorElsewhere(files, environment: environment)
          ? 'the tutor runs on your other PC now'
          : 'no tutor launcher found';
      guardLog('$reason: $route not opened, lock unchanged');
      _cannotOpen(reason);
      return false;
    }
    final task = tutorTask(host.model.screen);
    var failed = false;
    await _enterHeld((hold) => hold.startTutor(route, task), () async {
      final opened = await _openTutor(route);
      failed = !opened;
      return opened;
    });
    return !failed;
  }

  /// The tutor as an ordinary window, with its launcher watched.
  Future<bool> _openTutor(String route) async {
    final result = await launchTutor(
      route,
      host.deps.files,
      spawn: spawn,
      which: which,
      environment: environment,
    );
    if (!result.ok) {
      _cannotOpen('could not open the tutor (${result.reason})');
      return false;
    }
    final generation = session.generation;
    watchExit(
      host.deps.after,
      result.child,
      (status) => unawaited(
        _queued<void>(() => _exited(route, status, generation), null),
      ),
    );
    return true;
  }

  /// The launcher failed late: no window opened. Only the session that press
  /// opened is ended; a review always falls open.
  Future<void> _exited(String route, int status, int generation) async {
    guardLog('the tutor launcher for $route exited $status');
    final message = 'the tutor exited $status';
    if (session.active && session.generation == generation) {
      await session.backToLock();
      _cannotOpen(message);
    } else {
      host.say(message);
    }
    if (isReviewRoute(route)) host.fallOpenReview();
  }

  void _cannotOpen(String reason) {
    host
      ..say(reason)
      ..learnUnavailable(reason);
  }
}
