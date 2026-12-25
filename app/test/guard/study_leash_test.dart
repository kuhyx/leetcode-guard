import 'dart:async';

import 'package:leetcode_guard/guard/focus_sight.dart';
import 'package:leetcode_guard/guard/study_leash.dart';
import 'package:test/test.dart';

import 'golden.dart';

const Map<String, Sight> _sights = {
  'ON_TASK': Sight.onTask,
  'AWAY': Sight.away,
  'BESIDE': Sight.beside,
  'UNKNOWN': Sight.unknown,
  'OTHER_LOCK': Sight.otherLock,
};

class _Rig {
  new({bool demo = false}) {
    leash = StudyLeash(
      after: (delay, body) => pending.add(body),
      uptime: () => clock,
      look: () {
        looks++;
        return look();
      },
      onLost: () => lost++,
      demo: demo,
    );
  }

  Duration clock = Duration.zero;
  int looks = 0;
  int lost = 0;
  Future<Sight> Function() look = () async => Sight.away;
  final pending = <void Function()>[];
  late final StudyLeash leash;

  /// [count] ticks, a second each.
  Future<void> ticks(int count) async {
    for (var i = 0; i < count; i++) {
      await pumpEventQueue();
      clock += leashTick;
      final batch = [...pending];
      pending.clear();
      for (final body in batch) {
        body();
      }
    }
  }
}

void main() {
  test('spends the budget as Python does', () {
    for (final row in golden('study_budgets').cast<Map<String, dynamic>>()) {
      final budget = AwayBudget();
      for (final step
          in (row['steps'] as List<dynamic>).cast<List<dynamic>>()) {
        final [name as String, seconds as num, away as num, ranOut as bool] =
            step;
        var out = false;
        if (name == 'opened') {
          budget.opened();
        } else {
          out = budget.spend(_sights[name]!, seconds.toDouble());
        }
        expect([budget.away, out], [away, ranOut], reason: '$step');
      }
    }
  });

  test('a demo has no leash', () {
    final rig = _Rig(demo: true);
    rig.leash.start();
    expect(rig.pending, isEmpty);
    expect(rig.looks, 0);
  });

  test('locks again after the launch time and the time away', () async {
    final log = catchLog();
    final rig = _Rig();
    rig.leash.start();
    rig.leash.start();
    expect(rig.pending, hasLength(1));
    final limit = (launchSeconds + awayLimitSeconds).toInt();
    await rig.ticks(limit - 1);
    expect(rig.lost, 0);
    await rig.ticks(1);
    expect(rig.lost, 1);
    expect(rig.leash.budget.away, awayLimitSeconds / 2);
    expect(rig.pending, isEmpty);
    expect(log.single, contains('locking again'));
  });

  test('a look still pending counts as unknown', () async {
    final rig = _Rig();
    final never = Completer<Sight>();
    rig.look = () => never.future;
    rig.leash.start();
    await rig.ticks(60);
    expect(rig.looks, 1);
    expect(rig.leash.budget.away, 0);
    expect(rig.lost, 0);
  });

  test('a failed look is unknown and looking goes on', () async {
    final log = catchLog();
    final rig = _Rig()..look = () async => throw StateError('no i3');
    rig.leash.start();
    await rig.ticks(3);
    expect(rig.looks, 4);
    expect(rig.leash.budget.away, 0);
    expect(log.first, contains('cannot check'));
  });

  test('stops, and ignores what was still on its way', () async {
    catchLog();
    final rig = _Rig();
    final late = Completer<Sight>();
    final failing = Completer<Sight>();
    rig.look = () => late.future;
    rig.leash
      ..start()
      ..stop()
      ..stop();
    rig.look = () => failing.future;
    rig.leash
      ..start()
      ..stop();
    late.complete(Sight.away);
    failing.completeError(StateError('late'));
    await rig.ticks(1);
    expect(rig.pending, isEmpty);
    expect(rig.lost, 0);
  });
}
