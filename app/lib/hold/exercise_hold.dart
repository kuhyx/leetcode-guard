/// Holds the exercise screen until told to stop.
///
/// Level-triggered: on every i3 event, and twice a second without one, it
/// looks at the whole scene and fixes what is wrong (`hold_plan.dart`). There
/// is no record of "what should have happened" that could go stale.
library;

import 'dart:async';

import 'package:leetcode_guard/hold/hold_commands.dart';
import 'package:leetcode_guard/hold/hold_plan.dart';
import 'package:leetcode_guard/hold/hold_slot.dart';
import 'package:leetcode_guard/hold/i3_client.dart';
import 'package:leetcode_guard/hold/i3_scene.dart';
import 'package:leetcode_guard/hold/search_tab.dart';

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

/// The screen; [run] returns when it is over.
class ExerciseHold {
  /// Holds with [i3]; [page] and [coach] start at once, [extra] when asked for.
  new({
    required I3Client i3,
    required Launch page,
    required Launch coach,
    required Launch extra,
    required void Function(String line) log,
    Duration Function()? now,
    Duration look = _kLook,
  }) : this._(
         i3,
         log,
         look,
         now ?? _clock(),
         HoldSlot(page, fits: isExercise, patience: _kPatience, tries: 2),
         HoldSlot(
           coach,
           fits: (window) => window.wmClass == kCoachClass,
           patience: const Duration(seconds: 10),
           tries: 3,
           quickEnd: const Duration(seconds: 5),
         ),
         HoldSlot(
           extra,
           fits: (window) => window.wmClass == kSearchClass,
           patience: _kPatience,
           tries: 1,
         ),
       );

  /// Holds the tutor alone; [tutor] starts it. With [adopt], a tutor window
  /// that is already open is taken as it is.
  new tutor({
    required I3Client i3,
    required Launch tutor,
    required void Function(String line) log,
    bool adopt = false,
    Duration Function()? now,
    Duration look = _kLook,
  }) : this._(
         i3,
         log,
         look,
         now ?? _clock(),
         HoldSlot(
           tutor,
           fits: (window) => window.wmClass == kTutorClass,
           patience: _kPatience,
           tries: 2,
           shared: true,
           adopt: adopt,
         ),
         null,
         null,
       );

  new _(
    this._i3,
    this._log,
    Duration look,
    this._now,
    this._page,
    this._coach,
    this._extra,
  ) : _wake = _Wake(look);

  static const _kLook = Duration(milliseconds: 500);
  static const _kPatience = Duration(seconds: 30);

  /// i3 may miss this many looks in a row before it counts as gone.
  static const _kMisses = 5;

  final I3Client _i3;
  final void Function(String line) _log;
  final Duration Function() _now;
  final HoldSlot _page;
  final HoldSlot? _coach;
  final HoldSlot? _extra;
  final _Wake _wake;
  var _before = const <int>{};

  /// Whether the extra tab is in front, or will be once it is open.
  var _extraInFront = false;

  static Duration Function() _clock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// Brings the extra tab to the front, or LeetCode back. The tutor has none.
  void turnTab() {
    _extraInFront = _extra != null && !_extraInFront;
    _wake.now();
  }

  /// Takes the screen and keeps it until [stop] completes.
  Future<HoldEnd> run(Future<void> stop) async {
    if (!await _i3.hasMode(kHoldMode)) return HoldEnd.noMode;
    var stopped = false;
    unawaited(
      stop.then((_) {
        stopped = true;
        _wake.now();
      }),
    );
    final events = (await _i3.events()).listen(
      (ctrlT) => ctrlT ? turnTab() : _wake.now(),
    );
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
        await _wake.next();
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
    _page.follow(scene, now, _before);
    _coach?.follow(scene, now, _before);
    final extra = _followExtra(scene, now);
    final front = _extraInFront && _page.id != null ? extra : null;
    final steps = holdSteps(
      scene,
      page: front ?? _page.id,
      coach: _coach?.id,
      behind: front == null ? extra : _page.id,
    );
    if (steps.isNotEmpty) await _i3.command(steps);
    // Only on the held workspace, so both windows open where they belong.
    if (scene.workspace != kHoldWorkspace) return;
    await _page.tend(now);
    if (_page.id == null) return;
    await _coach?.tend(now);
    await _tendExtra(now);
  }

  /// The extra tab's window; closing it brings LeetCode back.
  int? _followExtra(I3Scene scene, Duration now) {
    final before = _extra?.id;
    _extra?.follow(scene, now, _before);
    if (before != null && _extra?.id == null) _extraInFront = false;
    return _extra?.id;
  }

  Future<void> _tendExtra(Duration now) async {
    final extra = _extra;
    if (extra == null || (!_extraInFront && extra.started == null)) return;
    await extra.tend(now);
    if (!extra.givenUp) return;
    _log('the extra tab did not open');
    extra.rest();
    _extraInFront = false;
  }

  Future<void> _release() async {
    _coach?.end?.call();
    _extra?.end?.call();
    try {
      final scene = await _i3.scene();
      await _i3.command(releaseSteps(scene, page: _page.id));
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
