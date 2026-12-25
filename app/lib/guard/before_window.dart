/// What a lock run does before its window's program may start.
///
/// GTK ends a program that finds no X server before any Dart runs, so the
/// command line waits for one (`gatelock.wait_for_x_server`) and then asks
/// its wrapper for the window with [exitWantsWindow]. The window's program
/// decides again from the start.
library;

import 'package:leetcode_guard/guard/evening.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_preview.dart';
import 'package:leetcode_guard/guard/lock_run.dart';

/// The exit code that makes `scripts/leetcode_guard_run.sh` go on as the
/// window's program, with the same arguments.
const exitWantsWindow = 75;

const _interval = Duration(seconds: 1);

/// How often a wait for X says that it still waits: a long silence looks like
/// a hung unit.
const _heartbeat = Duration(minutes: 5);

/// Waits until [probe] finds an X server; false once [timeout] is over. Null
/// waits for as long as it takes: a lock that gives up is a way round it.
Future<bool> waitForXServer(
  Duration? timeout, {
  required bool Function() probe,
  Future<void> Function(Duration) sleep = Future<void>.delayed,
  String? display,
}) async {
  var waited = Duration.zero;
  while (!probe()) {
    if (timeout != null && waited >= timeout) {
      // One look is no wait: whoever asked for it says what it means.
      if (waited > Duration.zero) {
        guardLog('no X server answered within ${timeout.inSeconds} s');
      }
      return false;
    }
    if (waited > Duration.zero &&
        waited.inSeconds % _heartbeat.inSeconds == 0) {
      guardLog(
        'no X server on ${display ?? '<unset>'} after ${waited.inSeconds} s: '
        'still waiting, nothing is locked',
      );
    }
    await sleep(_interval);
    waited += _interval;
  }
  if (waited > Duration.zero) {
    guardLog('X server answered after ${waited.inSeconds} s; arming now');
  }
  return true;
}

/// The exit code of a [kind] run that ends without a window, else
/// [exitWantsWindow].
Future<int> lockBeforeWindow(RunParts parts, RunKind kind) async {
  switch (kind) {
    case .evening:
      final early = await eveningPreflight(
        parts.files.ledger,
        waitForX: parts.waitForX,
        keyFile: parts.keyFile,
        now: parts.clock(),
        out: parts.out,
        err: parts.err,
      );
      if (early != null) return early;
    case .production:
      await parts.waitForX(null);
    case .demo:
      if (!await parts.waitForX(Duration.zero)) {
        return await cmdLock(parts, kind);
      }
  }
  return exitWantsWindow;
}

/// The same for the preview of tomorrow's lock.
Future<int> tomorrowBeforeWindow(RunParts parts) async =>
    decideTomorrow(parts).state.locked && await parts.waitForX(Duration.zero)
    ? exitWantsWindow
    : await cmdTomorrow(parts);
