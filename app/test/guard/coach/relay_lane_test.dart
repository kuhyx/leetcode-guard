import 'dart:async';

import 'package:leetcode_guard/guard/coach/relay_done.dart';
import 'package:leetcode_guard/guard/coach/relay_lane.dart';
import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:leetcode_guard/guard/coach/relay_stop.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

Request req(String rid) => Request(rid, 'hint', 'dev', const {}, 'phone');

int clock() => 1000;

void main() {
  late String path;
  setUp(() => path = '${tempHome().home}/done.jsonl');

  test('one at a time, in order, stored before anyone hears', () async {
    final log = catchLog();
    final gates = <String, Completer<void>>{};
    final seen = <String>[];
    var active = 0;
    late Lane lane;
    lane = Lane(
      (r) async {
        expect(++active, 1);
        final gate = gates[r.rid] = Completer<void>();
        await gate.future;
        active--;
        if (r.rid == 'b') throw StateError('boom');
        return {'rid': r.rid};
      },
      DoneMap(path, clock),
      clockMs: clock,
      pace: 0,
    );
    lane.onBusy.add((rid) => seen.add('busy $rid'));
    lane.onResult.add((r, result) {
      expect(lane.result(r.rid), result);
      seen.add('result ${r.rid} ${result['code'] ?? 'ok'}');
    });
    final stop = StopSignal();
    final running = lane.run(stop);
    await expectLater(lane.run(stop), throwsStateError);
    expect(lane.submit(req('a')), isNull);
    expect(lane.submit(req('a')), isNull);
    expect(lane.submit(req('b')), isNull);
    expect(lane.known('a') && lane.known('b'), isTrue);
    expect(lane.known('z'), isFalse);
    await pumpEventQueue();
    expect(lane.busy, 'a');
    expect(lane.submit(req('a')), isNull);
    expect(lane.result('a'), isNull);
    gates['a']!.complete();
    await pumpEventQueue();
    // The drain at SIGTERM finishes the running request, and only that.
    lane.submit(req('c'));
    stop.set();
    lane.stop();
    gates['b']!.complete();
    await running;
    expect(seen, [
      'busy a',
      'busy null',
      'result a ok',
      'busy b',
      'busy null',
      'result b worker_error',
    ]);
    expect(lane.busy, isNull);
    expect(lane.known('c'), isTrue);
    expect(lane.result('c'), isNull);
    expect(log.single, startsWith('request b (hint) crashed: Bad state: boom'));
    // A restart still knows the rid.
    final again = Lane((r) async => {}, DoneMap(path, clock), clockMs: clock);
    expect(again.submit(req('a')), {'rid': 'a'});
    expect(again.now(), 1000);
  });

  test('a full queue answers rate_limited and keeps the answer', () {
    final lane = Lane((r) async => {}, DoneMap(path, clock), clockMs: clock);
    for (var i = 0; i < maxQueued; i++) {
      expect(lane.submit(req('$i')), isNull);
    }
    final refused = lane.submit(req('x'));
    expect(refused, {
      'ok': false,
      'at': 1000,
      'code': 'rate_limited',
      'error': 'The PC is busy with earlier requests; send again shortly.',
      'retry': true,
      'retry_after_ms': 15000,
    });
    expect(lane.submit(req('x')), refused);
  });

  test('starts are paced', () async {
    final starts = <int>[];
    final watch = Stopwatch()..start();
    final both = Completer<void>();
    final lane = Lane(
      (r) async {
        starts.add(watch.elapsedMilliseconds);
        if (starts.length == 2) both.complete();
        return {};
      },
      DoneMap(path, clock),
      clockMs: clock,
      pace: 0.3,
    );
    final stop = StopSignal();
    final running = lane.run(stop);
    lane
      ..submit(req('a'))
      ..submit(req('b'));
    await both.future;
    expect(starts[1] - starts[0], greaterThanOrEqualTo(290));
    stop.set();
    lane.stop();
    await running;
  });
}
