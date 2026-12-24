/// Holds the exercise screen until told to stop.
///
/// Level-triggered: on every i3 event, and twice a second without one, it
/// looks at the whole scene and fixes what is wrong (`hold_plan.dart`). There
/// is no record of "what should have happened" that could go stale.
library;

import 'dart:async';

import 'package:leetcode_guard/hold/hold_commands.dart';
import 'package:leetcode_guard/hold/hold_plan.dart';
import 'package:leetcode_guard/hold/i3_client.dart';
import 'package:leetcode_guard/hold/i3_scene.dart';

/// How a hold ended; the index is not the exit code, [code] is.
enum HoldEnd {
  /// Asked to stop: a solve landed, or "Back to lock".
  stopped(0),

  /// The i3 config has no `exercise` mode, so nothing was done.
  noMode(3),

  /// The page did not open; the PC was given back.
  noPage(4),

  /// i3 stopped answering.
  noDesktop(5);

  new(this.code);

  /// The exit code of the program.
  final int code;
}

/// Starts one of the two programs and returns how to end it.
typedef Launch = Future<void Function()> Function();

/// One of the two windows: whether it is there, and when it was last started.
class _Slot {
  new(
    this.launch, {
    required this.patience,
    required this.tries,
    this.quickEnd = Duration.zero,
  });

  final Launch launch;

  /// How long a start may take before it counts as failed.
  final Duration patience;

  /// How many starts in a row may fail.
  final int tries;

  /// A window gone sooner than this counts as a failed start. Zero for the
  /// page: closing it twice in a row must not end the hold.
  final Duration quickEnd;

  int? id;
  int failed = 0;
  Duration? started;
  Duration found = Duration.zero;
  void Function()? end;

  bool get givenUp => failed >= tries;

  /// Starts the program again when it is due.
  Future<void> tend(Duration now) async {
    if (id != null || givenUp) return;
    final since = started;
    if (since != null && now - since < patience) return;
    if (since != null) failed++;
    if (givenUp) return;
    started = now;
    end = await launch();
  }

  /// Follows the window: gone means due again, found means it worked.
  void follow(I3Scene scene, Duration now, bool Function(I3Window) fits) {
    if (id != null && scene.window(id) == null) {
      failed = now - found < quickEnd ? failed + 1 : 0;
      id = null;
      started = null;
    }
    if (id != null) return;
    id = scene.windows.where(fits).firstOrNull?.id;
    if (id != null) found = now;
  }
}

/// The screen; [run] returns when it is over.
class ExerciseHold {
  /// Holds with [_i3], starting the page and the coach with the two launchers.
  new({
    required this._i3,
    required Launch page,
    required Launch coach,
    required this._log,
    Duration Function()? now,
    this._look = const Duration(milliseconds: 500),
  }) : _now = now ?? _clock(),
       _page = _Slot(page, patience: const Duration(seconds: 30), tries: 2),
       _coach = _Slot(
         coach,
         patience: const Duration(seconds: 10),
         tries: 3,
         quickEnd: const Duration(seconds: 5),
       );

  /// i3 may miss this many looks in a row before it counts as gone.
  static const _kMisses = 5;

  final I3Client _i3;
  final void Function(String line) _log;
  final Duration _look;
  final Duration Function() _now;
  final _Slot _page;
  final _Slot _coach;
  var _before = const <int>{};

  static Duration Function() _clock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// Takes the screen and keeps it until [stop] completes.
  Future<HoldEnd> run(Future<void> stop) async {
    if (!await _i3.hasMode(kHoldMode)) return HoldEnd.noMode;
    var stopped = false;
    final wake = _Wake(_look);
    unawaited(
      stop.then((_) {
        stopped = true;
        wake.now();
      }),
    );
    final events = (await _i3.events()).listen((_) => wake.now());
    try {
      // Pages open before this one are not the exercise that was asked for.
      _before = {for (final window in (await _i3.scene()).windows) window.id};
      var misses = 0;
      while (!stopped) {
        try {
          await _step();
          misses = 0;
        } on I3Unreachable catch (error) {
          _log('$error');
          if (++misses >= _kMisses) return HoldEnd.noDesktop;
        }
        if (_page.givenUp) return HoldEnd.noPage;
        await wake.next();
      }
      return HoldEnd.stopped;
    } finally {
      await events.cancel();
      _i3.close();
      await _release();
    }
  }

  Future<void> _step() async {
    final scene = await _i3.scene();
    final now = _now();
    _page.follow(
      scene,
      now,
      (window) => !_before.contains(window.id) && isExercise(window),
    );
    _coach.follow(
      scene,
      now,
      (window) => !_before.contains(window.id) && window.wmClass == kCoachClass,
    );
    final steps = holdSteps(scene, page: _page.id, coach: _coach.id);
    if (steps.isNotEmpty) await _i3.command(steps);
    // Only on the held workspace, so both windows open where they belong.
    if (scene.workspace != kHoldWorkspace) return;
    await _page.tend(now);
    if (_page.id != null) await _coach.tend(now);
  }

  Future<void> _release() async {
    _coach.end?.call();
    try {
      final scene = await _i3.scene();
      await _i3.command(releaseSteps(scene, page: _page.id, coach: _coach.id));
    } on I3Unreachable catch (error) {
      _log('the PC may still be held: $error');
    }
  }
}

/// Sleeps until an event or the next regular look.
class _Wake {
  new(this._look);

  final Duration _look;
  var _waiting = Completer<void>();

  void now() {
    if (!_waiting.isCompleted) _waiting.complete();
  }

  Future<void> next() async {
    await _waiting.future.timeout(_look, onTimeout: () {});
    _waiting = Completer<void>();
  }
}
