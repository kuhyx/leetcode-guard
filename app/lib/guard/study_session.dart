/// Going into study mode and back (`_lock_study.py`, `_study_restart.py`).
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/focus_sight.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/study_leash.dart';
import 'package:leetcode_guard/guard/study_restart.dart';
import 'package:leetcode_guard/guard/study_strip.dart';

/// Whether the lock is off the screen, and everything that goes with it: the
/// leash, the hold, the strip and the restart marker.
///
/// Its calls must not overlap; `LockStudy` queues them.
class StudySession {
  /// Over [host]; [look] is one look at the focus, [onLost] runs when the
  /// leash gives up.
  new(
    this.host, {
    required Future<Sight> Function() look,
    required void Function() onLost,
    StudyMarker? marker,
  }) : marker = marker ?? StudyMarker(),
       strip = StudyStrip(host),
       leash = StudyLeash(
         after: host.deps.after,
         uptime: host.deps.uptime,
         look: look,
         onLost: onLost,
         demo: host.run.demo,
       );

  /// The lock.
  final LockHost host;

  /// The restart memory.
  final StudyMarker marker;

  /// The strip.
  final StudyStrip strip;

  /// The watch over the focus.
  final StudyLeash leash;

  /// Whether the lock is off the screen.
  bool get active => _active;
  bool _active = false;

  /// Which study session this is; a new one each time the lock stands down.
  int get generation => _generation;
  int _generation = 0;

  Duration _since = Duration.zero;

  bool get _remembers => host.remembersStudy && !host.run.demo;

  /// Stands the lock down and runs [spawn]. A failed spawn puts the lock back.
  ///
  /// The caller has found its launcher already: finding none after the lock
  /// stood down would leave the PC open for nothing. False only when [spawn]
  /// failed.
  Future<bool> enter(
    Future<bool> Function() spawn, {
    required bool held,
  }) async {
    // A second problem while studying: nothing to take down.
    if (_active) {
      final opened = await _spawned(spawn);
      leash.start();
      return opened;
    }
    var down = false;
    try {
      down = await host.screen.suspend(held: held);
    } on Object catch (error, trace) {
      guardLog('could not stand the lock down: $error\n$trace');
      await _resume();
    }
    if (!down) {
      host.say('could not stand the lock down');
      return true;
    }
    _active = true;
    _generation++;
    _since = host.deps.uptime();
    guardLog('study mode ON: this machine is NOT locked');
    if (!await _spawned(spawn)) {
      // Nothing to study with, so the PC is not left open.
      _logOff();
      await _resume();
      return false;
    }
    if (_remembers) marker.write(Day.local(host.deps.now()));
    leash.start();
    strip.show();
    return true;
  }

  /// The held screen is given up while studying goes on in a plain window.
  Future<void> unhold() async {
    try {
      if (!await host.screen.suspend(held: false)) {
        guardLog('the text consoles may still be off');
      }
    } on Object catch (error, trace) {
      guardLog('could not stand the lock down again: $error\n$trace');
    }
  }

  /// Ends study mode for a real reason: a restart does not come back to it.
  Future<bool> backToLock() async {
    if (_remembers) marker.clear();
    return await relock();
  }

  /// Puts the lock back and keeps the marker. Whether study mode was on. The
  /// strip goes before the resume, so no late tick meets a locked screen.
  Future<bool> relock() async {
    if (!_active) return false;
    leash.stop();
    host.deps.hold?.stop();
    strip.drop();
    _logOff();
    if (!await _resume()) {
      host.say('the lock is back but could not re-take the input grab');
    }
    return true;
  }

  /// The process is leaving. With a marker nothing is locked again: the next
  /// start decides what the screen shows.
  Future<void> windDown() async {
    leash.stop();
    if (_active && _remembers) {
      host.deps.hold?.stop();
      strip.drop();
    } else {
      await relock();
    }
  }

  void _logOff() {
    _active = false;
    final seconds = (host.deps.uptime() - _since).inSeconds;
    guardLog('study mode OFF after ${seconds}s; the lock is back');
  }

  Future<bool> _resume() async {
    try {
      return await host.screen.resume();
    } on Object catch (error, trace) {
      guardLog('could not put the lock back: $error\n$trace');
      return false;
    }
  }

  Future<bool> _spawned(Future<bool> Function() spawn) async {
    try {
      return await spawn();
    } on Object catch (error, trace) {
      guardLog('the launch raised; treating as a failure: $error\n$trace');
      return false;
    }
  }
}
