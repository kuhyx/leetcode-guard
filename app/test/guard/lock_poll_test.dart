import 'dart:async';

import 'package:leetcode_guard/guard/lock_poll.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'lock_after.dart';

const gap = Duration(seconds: 30);
const second = Duration(seconds: 1);

void main() {
  test('counts as Python does', () {
    final state = PollState();
    for (final row in golden('session_poll').cast<Map<String, dynamic>>()) {
      state.record(usable: row['usable'] as bool);
      expect(state.ticks, row['ticks']);
      expect(state.consecutiveUnverifiable, row['unverifiable']);
    }
  });

  test('ticks at once, then one gap after each result', () async {
    final later = Later();
    final seen = <int?>[];
    var runs = 0;
    final poller = Poller<int>(
      work: () async => ++runs,
      onResult: seen.add,
      interval: gap,
      after: later.after,
    )..start();
    await later.pass();
    expect(seen, [1]);
    await later.pass(gap - second);
    expect(seen, [1]);
    await later.pass(second);
    expect(seen, [1, 2]);
    expect(poller.lastWasPoke, isFalse);
    poller.poke();
    await later.pass();
    expect(seen, [1, 2, 3]);
    expect(poller.lastWasPoke, isTrue);
    // The overtaken tick does nothing; the next is a gap after the poke.
    await later.pass(gap - second);
    expect(seen, [1, 2, 3]);
    await later.pass(second);
    expect(seen, [1, 2, 3, 4]);
    poller
      ..stop()
      ..stop()
      ..poke();
    await later.pass(gap * 3);
    expect(seen, hasLength(4));
  });

  test('pokes during a check or its handling make one more', () async {
    final later = Later();
    final answers = <Completer<int>>[];
    final flags = <bool>[];
    late final Poller<int> poller;
    poller = Poller<int>(
      work: () {
        answers.add(Completer());
        return answers.last.future;
      },
      onResult: (_) {
        flags.add(poller.lastWasPoke);
        if (flags.length == 2) poller.poke();
      },
      interval: gap,
      after: later.after,
    );
    poller
      ..poke()
      ..start()
      ..poke()
      ..poke();
    answers[0].complete(0);
    await later.pass();
    expect(answers, hasLength(2));
    answers[1].complete(1);
    await later.pass();
    expect(answers, hasLength(3));
    answers[2].complete(2);
    await later.pass();
    expect(flags, [false, true, true]);
    expect(answers, hasLength(3));
  });

  test('a stop during a check or its handling ends it', () async {
    final later = Later();
    final answer = Completer<int>();
    var handled = 0;
    final poller =
        Poller<int>(
            work: () => answer.future,
            onResult: (_) => handled++,
            interval: gap,
            after: later.after,
          )
          ..start()
          ..stop();
    expect(poller.stopped, isTrue);
    answer.complete(1);
    await later.pass(gap);
    expect(handled, 0);

    late final Poller<int> second;
    second = Poller<int>(
      work: () async => 1,
      onResult: (_) => second.stop(),
      interval: gap,
      after: later.after,
    )..start();
    await later.pass();
    expect(later.jobs, isEmpty);
  });

  test('crashes are logged and the loop goes on', () async {
    final log = catchLog();
    final later = Later();
    final seen = <int?>[];
    var runs = 0;
    var watches = 0;
    Poller<int>(
      work: () async => ++runs == 1 ? throw StateError('work') : runs,
      onResult: (result) {
        seen.add(result);
        throw StateError('handler');
      },
      interval: gap,
      after: later.after,
      onWatch: () {
        watches++;
        if (watches == 1) throw StateError('watch');
        return watches == 3;
      },
    ).start();
    await later.pass(second * 2);
    expect(seen, [null]);
    await later.pass(second);
    expect(seen, [null, 2]);
    expect(log, hasLength(4));
  });

  test('a watch ends with the loop', () async {
    final later = Later();
    Poller<int>(
        work: () async => 1,
        onResult: (_) {},
        interval: gap,
        after: later.after,
        onWatch: () => false,
      )
      ..start()
      ..stop();
    await later.pass(second);
    expect(later.jobs, isEmpty);
  });
}
