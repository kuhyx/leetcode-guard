import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/hold/exercise_watch.dart';

import '../support/fake_screen_hold.dart';

void main() {
  late FakeScreenHold phone;
  late ExerciseWatch watch;
  setUp(() => watch = ExerciseWatch(hold: phone = FakeScreenHold()));

  test('nothing is held until LeetCode says what is solved', () async {
    for (var i = 0; i < kMaxSilent * 2; i++) {
      await watch.asked();
      await watch.answered(null);
    }
    expect(watch.phase, HoldPhase.waiting);
    expect(phone.on, isFalse);
    await watch.answered({'1'});
    expect(watch.phase, HoldPhase.held);
    expect(phone.on, isTrue);
  });

  test('only a new solve ends it, and it stays ended', () async {
    await watch.answered({'1', '2'});
    await watch.answered({'1', '2'});
    await watch.answered({'2'}); // an old row fell off the list
    expect(watch.held, isTrue);
    await watch.answered({'2', '3'});
    expect(watch.phase, HoldPhase.solved);
    expect(phone.on, isFalse);
    await watch.answered({'2', '3'});
    await watch.asked();
    await watch.letGo();
    expect(watch.phase, HoldPhase.solved);
    expect(phone.on, isFalse);
  });

  test('LeetCode silent for too long gives the phone back', () async {
    await watch.answered({'1'});
    for (var i = 0; i < kMaxSilent; i++) {
      await watch.asked();
    }
    expect(watch.held, isTrue);
    await watch.asked();
    expect(watch.phase, HoldPhase.released);
    expect(phone.on, isFalse);
  });

  test('a reply starts the count of silent checks again', () async {
    for (var round = 0; round < 3; round++) {
      await watch.answered({'1'});
      for (var i = 0; i < kMaxSilent; i++) {
        await watch.asked();
      }
    }
    expect(watch.held, isTrue);
  });

  test('a phone that can not be held is never called held', () async {
    phone.allowed = false;
    await watch.answered({'1'});
    expect(watch.phase, HoldPhase.refused);
    phone.allowed = true;
    await watch.answered({'1'});
    expect(watch.phase, HoldPhase.held);
  });

  test('let go while Android is still busy: the phone is free after', () async {
    final slow = phone.slow = Completer<void>();
    final answer = watch.answered({'1'});
    await watch.letGo();
    slow.complete();
    await answer;
    expect(watch.phase, HoldPhase.released);
    expect(phone.on, isFalse);
  });

  test('the page goes away: so does the hold, even a late one', () async {
    await watch.answered({'1'});
    watch.dispose();
    expect(phone.on, isFalse);

    final late = ExerciseWatch(hold: phone);
    final slow = phone.slow = Completer<void>();
    final answer = late.answered({'1'});
    late.dispose();
    slow.complete();
    await answer;
    expect(phone.on, isFalse);
  });
}
