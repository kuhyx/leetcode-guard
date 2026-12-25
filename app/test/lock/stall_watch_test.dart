import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/lock/stall_watch.dart';

import '../guard/golden.dart';
import '../guard/home.dart';

void main() {
  test('a late beat is logged with the load of the PC, others are not', () {
    final log = catchLog();
    var now = Duration.zero;
    late void Function(Timer timer) beat;
    final timer = watchStalls(
      repeat: (pause, body) {
        expect(pause, stallBeat);
        beat = body;
        return Timer(Duration.zero, () {});
      },
      clock: () => now,
      load: () => 'busy',
    );
    now += const Duration(milliseconds: 590);
    beat(timer);
    expect(log, isEmpty);
    now += const Duration(milliseconds: 2300);
    beat(timer);
    expect(log, ['the lock stood still for 2200 ms: busy']);
    now += stallBeat;
    beat(timer);
    expect(log, hasLength(1));
    timer.cancel();
  });

  test('the real clock and the real load', () {
    watchStalls().cancel();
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
