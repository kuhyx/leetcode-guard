/// What the lock is handed besides its `LockDeps`, and how it runs what may
/// fail or hang (`_lock.py`).
library;

import 'dart:async';

import 'package:leetcode_guard/guard/launch_watch.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_carrot.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// How long the way out waits for study mode to put the lock back.
const studyDeadline = Duration(seconds: 5);

/// What the lock reaches outside its own files. All of it is off unless given.
class LockExtras {
  /// Give what this run may touch.
  const new({
    this.curriculum,
    this.keyFile = defaultKeyPath,
    this.onWrite,
    this.sync,
    this.takeTurn,
    this.morning,
    this.environment,
    this.which = findProgram,
  });

  /// The path of the shipped `curriculum.json`; null pays no theory.
  final String? curriculum;

  /// The ledger's key file: the evening lock reads it at every look.
  final String keyFile;

  /// Told of every change of the ledger's file: push it to the phone.
  final void Function()? onWrite;

  /// Copies the ledger to the sync repo, once the window is gone.
  final Future<void> Function()? sync;

  /// Publishes this lock's claim, waits for its turn when `wait`, and takes
  /// the screen. The window gives the claim back when it closes.
  final Future<void> Function({required bool wait})? takeTurn;

  /// Whether the morning session stands the lock down; null is the real one.
  final MorningCheck? morning;

  /// The process environment; null is the real one.
  final Map<String, String>? environment;

  /// Finds a program on `PATH`.
  final Which which;
}

/// Runs [body]; a failure is logged as [what] and goes no further.
Future<void> logged(String what, Future<void> Function() body) async {
  try {
    await body();
  } on Object catch (error, trace) {
    guardLog('$what failed: $error\n$trace');
  }
}

/// Starts [body] and does not wait for it.
void background(String what, Future<void> Function() body) =>
    unawaited(logged(what, body));

/// Runs [body], but waits no longer than [studyDeadline]: whatever hangs must
/// not keep the lock up.
Future<void> bounded(After after, String what, Future<void> Function() body) {
  final over = Completer<void>();
  void end() {
    if (!over.isCompleted) over.complete();
  }

  after(studyDeadline, () {
    if (!over.isCompleted) guardLog('$what takes too long; going on');
    end();
  });
  unawaited(logged(what, body).then((_) => end()));
  return over.future;
}
