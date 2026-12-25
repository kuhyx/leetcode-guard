import 'dart:async';

import 'package:leetcode_guard/guard/coach/relay_outbox.dart';
import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:leetcode_guard/guard/coach/relay_stop.dart';
import 'package:test/test.dart';

import '../golden.dart';

void main() {
  test('order, latest-wins, and a failed write keeps its place', () async {
    final log = catchLog();
    final out = <String>[];
    var broken = true;
    final box = Outbox();
    Future<void> Function() write(String name) => () async {
      if (broken) throw const RtdbError('down');
      out.add(name);
    };
    box
      ..put('state', write('old'), latest: 'state')
      ..put('result', write('result'))
      ..put('state', write('new'), latest: 'state');
    expect(box.pending(), ['result', 'state']);
    expect(await box.drain(), isFalse);
    expect(box.pending(), ['result', 'state']);
    expect(log, ['RTDB result failed: down']);
    broken = false;
    expect(await box.drain(), isTrue);
    expect(out, ['result', 'new']);
  });

  test('a failed write is dropped when a newer one waits', () async {
    catchLog();
    final box = Outbox();
    box.put('state', () async {
      box.put('state', () async {}, latest: 'state');
      throw const RtdbError('down');
    }, latest: 'state');
    expect(await box.drain(), isFalse);
    expect(box.pending(), ['state']);
  });

  test('two drains at once write one at a time', () async {
    final gate = Completer<void>();
    final out = <int>[];
    final box = Outbox()
      ..put('a', () async {
        await gate.future;
        out.add(1);
      })
      ..put('b', () async => out.add(2));
    final both = [box.drain(), box.drain()];
    gate.complete();
    expect(await Future.wait(both), [true, true]);
    expect(out, [1, 2]);
  });

  test('the loop backs off and stops', () async {
    catchLog();
    final stop = StopSignal();
    final pauses = <double>[];
    var fails = 7;
    final written = Completer<void>();
    final box = Outbox();
    final running = box.run(stop, wait: (s) async => pauses.add(s));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    box.put('a', () async {
      if (fails-- > 0) throw const RtdbError('down');
      written.complete();
    });
    await written.future;
    stop.set();
    box.wake();
    await running;
    expect(pauses, [1, 2, 5, 10, 30, 30, 30]);
  });

  test('a backoff ends at the stop signal', () async {
    catchLog();
    final stop = StopSignal();
    final box = Outbox()..put('a', () async => throw const RtdbError('x'));
    final running = box.run(stop);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    stop.set();
    await running;
    expect(box.pending(), ['a']);
  });
}
