/// Says why the window stood still (`_stall_watchdog.py`).
///
/// Drawing and the rules share one thread, so the line comes right after the
/// stall and not during it. The state of the PC is still the one of the stall:
/// the kernel's pressure figures look back ten seconds.
library;

import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/lock/lock_guard.dart';

/// How often the thread shows that it runs.
const stallBeat = Duration(milliseconds: 100);

/// A beat this much too late is worth a line.
const stallLimit = Duration(milliseconds: 500);

/// What the kernel in [proc] says of the load of the PC, on one line.
String systemLoad([String proc = '/proc']) {
  final said = <String>[];
  for (final name in const [
    'pressure/cpu',
    'pressure/io',
    'pressure/memory',
    'loadavg',
  ]) {
    try {
      final text = File('$proc/$name').readAsStringSync().trim();
      said.add('$name: ${text.replaceAll('\n', ' | ')}');
    } on FileSystemException catch (error) {
      said.add('$name: unknown (${error.message})');
    }
  }
  return said.join('; ');
}

/// Watches the thread it runs on until the timer is cancelled. [clock] counts
/// from any start, and not while the PC sleeps.
Timer watchStalls({
  Repeat repeat = Timer.periodic,
  Duration Function()? clock,
  String Function() load = systemLoad,
}) {
  final now = clock ?? _sinceNow();
  var last = now();
  return repeat(stallBeat, (_) {
    final at = now();
    final late = at - last - stallBeat;
    last = at;
    if (late < stallLimit) return;
    guardLog('the lock stood still for ${late.inMilliseconds} ms: ${load()}');
  });
}

Duration Function() _sinceNow() {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
}
