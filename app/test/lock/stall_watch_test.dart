import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/guard/error_report.dart';
import 'package:leetcode_guard/lock/stall_watch.dart';

import '../guard/golden.dart';
import '../guard/home.dart';

/// A watch whose beats, clock and service the test moves by hand.
class _Beats {
  new() {
    stood();
    _timer = watchStalls(
      ErrorReporter(spool: '$_home/spool'),
      pc: PcStall('$_home/group'),
      repeat: (pause, body) {
        expect(pause, stallBeat);
        _beat = body;
        return Timer(Duration.zero, () {});
      },
      clock: () => _now,
      load: () => 'busy',
    );
    addTearDown(_timer.cancel);
  }

  final String _home = tempHome().home;
  final Map<String, int> _totals = {'cpu': 0, 'memory': 0, 'io': 0};
  Duration _now = Duration.zero;
  late void Function(Timer timer) _beat;
  late final Timer _timer;

  /// The PC holds the service still for these milliseconds more.
  void stood({int cpu = 0, int memory = 0, int io = 0}) {
    final more = {'cpu': cpu, 'memory': memory, 'io': io};
    for (final MapEntry(key: name, value: ms) in more.entries) {
      final total = _totals[name] = _totals[name]! + ms * 1000;
      put(
        '$_home/group/$name.pressure',
        'some avg10=0.00 total=99999999\nfull avg10=0.00 total=$total\n',
      );
    }
  }

  /// The next beat comes [ms] milliseconds after the last one.
  void after(int ms) {
    _now += Duration(milliseconds: ms);
    _beat(_timer);
  }

  List<Object?> get reports {
    final file = File('$_home/spool/$errorApp.jsonl');
    if (!file.existsSync()) return const [];
    return [for (final line in file.readAsLinesSync()) jsonDecode(line)];
  }
}

void main() {
  test('a late beat is logged with the load of the PC, others are not', () {
    final log = catchLog();
    final beats = _Beats()..after(590);
    expect(log, isEmpty);
    beats.after(2300);
    expect(log, [
      'the lock stood still for 2200 ms, 0 ms of it the PC did: busy',
    ]);
    beats.after(100);
    expect(log, hasLength(1));
  });

  test('only a stall of the lock itself over a second is a report', () {
    catchLog();
    // Idle, a short stall, and a long one that was the PC's.
    final beats = _Beats()
      ..after(100)
      ..after(1100)
      ..stood(memory: 1500, io: 1400)
      ..after(2500);
    expect(beats.reports, isEmpty);
    beats
      ..stood(cpu: 100, io: 200)
      ..after(2500);
    expect(beats.reports, [
      allOf(
        containsPair('kind', 'perf.slow'),
        containsPair('operation', 'lock.frame'),
        containsPair('durationMs', 2400),
        containsPair('pcStalledMs', 300),
        containsPair('still', false),
      ),
    ]);
  });

  test('a real blocked thread is a report', () async {
    catchLog();
    final spool = tempHome().home;
    final timer = watchStalls(
      ErrorReporter(spool: spool),
      pc: PcStall('$spool/none'),
    );
    addTearDown(timer.cancel);
    sleep(const Duration(milliseconds: 1400));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    // A full PC may add a report of its own stall: this one is the first.
    final first = File('$spool/$errorApp.jsonl').readAsLinesSync().first;
    expect(first, contains('"operation": "lock.frame"'));
    expect((jsonDecode(first) as Map)['durationMs'], greaterThan(1200));
  });

  test('only a service of its own says how long the PC held the lock', () {
    final log = catchLog();
    final home = tempHome().home;
    expect(PcStall.ownService('$home/gone'), isNull);
    expect(log, [startsWith('the group of the lock is unknown: ')]);
    put('$home/cgroup', '0::/user.slice/tmux.scope\n');
    expect(PcStall.ownService(home), isNull);
    put('$home/cgroup', '0::/user.slice/lock.service\n');
    expect(
      PcStall.ownService(home, '/groups'),
      '/groups/user.slice/lock.service',
    );
    expect(PcStall().sinceLast().isNegative, isFalse);
  });

  test('the real clock and the real load', () {
    watchStalls(ErrorReporter(spool: tempHome().home)).cancel();
    expect(systemLoad(), contains('loadavg: '));
  });

  test('the load names what it could not read', () {
    final proc = tempHome().home;
    put('$proc/pressure/cpu', 'some avg10=1.00\nfull avg10=0.00\n');
    put('$proc/loadavg', '1.0 2.0 3.0\n');
    final load = systemLoad(proc);
    expect(load, startsWith('pressure/cpu: some avg10=1.00 | full avg10=0.00'));
    expect(load, contains('pressure/io: unknown ('));
    expect(load, endsWith('loadavg: 1.0 2.0 3.0'));
  });
}
