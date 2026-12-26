/// Says why the window stood still, and reports a stall that is the lock's own.
///
/// Drawing and the rules share one thread, so the line comes right after the
/// stall and not during it. The state of the PC is still the one of the stall:
/// the kernel's pressure figures look back ten seconds.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:leetcode_guard/guard/error_report.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/lock/lock_guard.dart';

/// How often the thread shows that it runs.
const stallBeat = Duration(milliseconds: 100);

/// A beat this much too late is worth a line.
const stallLimit = Duration(milliseconds: 500);

/// A stall of the lock itself over this is a report: the user waits for it.
const stallReport = Duration(seconds: 1);

/// How long the PC held this program still, from the kernel's pressure totals
/// of its own service. Another kind of group (a terminal's) also counts other
/// programs, so it says nothing.
class PcStall {
  /// Watches the group of this process; tests give their own [group].
  new([String? group]) : _group = group ?? ownService() {
    _last = _read();
  }

  static final _full = RegExp(r'^full .*total=(\d+)', multiLine: true);

  final String? _group;
  late List<int>? _last;

  /// The folder of the service that [proc] says this process runs in.
  static String? ownService([
    String proc = '/proc/self',
    String groups = '/sys/fs/cgroup',
  ]) {
    try {
      final name = File('$proc/cgroup').readAsStringSync().trim();
      if (name.endsWith('.service')) return '$groups${name.split(':').last}';
    } on FileSystemException catch (error) {
      guardLog('the group of the lock is unknown: ${error.message}');
    }
    return null;
  }

  List<int>? _read() {
    final group = _group;
    if (group == null) return null;
    try {
      return [
        for (final name in const ['cpu', 'memory', 'io'])
          int.parse(
            _full
                    .firstMatch(
                      File('$group/$name.pressure').readAsStringSync(),
                    )
                    ?.group(1) ??
                '0',
          ),
      ];
    } on FileSystemException {
      // The kernel may not count it; then nothing is taken off a stall.
      return null;
    }
  }

  /// The time stood still since the last call; zero when unknown. A page read
  /// back from swap counts as memory and as disk: the larger one is taken.
  Duration sinceLast() {
    final before = _last;
    final now = _last = _read();
    if (before == null || now == null) return Duration.zero;
    final [cpu, memory, disk] = [
      for (final (index, total) in now.indexed) max(total - before[index], 0),
    ];
    return Duration(microseconds: cpu + max(memory, disk));
  }
}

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
/// from any start, and not while the PC sleeps. [errors] gets each stall over
/// [stallReport] that [pc] does not explain; the rest is only logged.
Timer watchStalls(
  ErrorReporter errors, {
  PcStall? pc,
  Repeat repeat = Timer.periodic,
  Duration Function()? clock,
  String Function() load = systemLoad,
}) {
  final now = clock ?? _sinceNow();
  final held = pc ?? PcStall();
  var last = now();
  return repeat(stallBeat, (_) {
    final at = now();
    final late = at - last - stallBeat;
    last = at;
    final byPc = held.sinceLast();
    if (late < stallLimit) return;
    guardLog(
      'the lock stood still for ${late.inMilliseconds} ms, '
      '${byPc.inMilliseconds} ms of it the PC did: ${load()}',
    );
    if (late - byPc <= stallReport) return;
    errors.slow(
      'lock.frame',
      late.inMilliseconds,
      waitId: '$pid-${at.inMilliseconds}',
      cause: {'pcStalledMs': byPc.inMilliseconds},
    );
  });
}

Duration Function() _sinceNow() {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
}
