import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/lock_claims.dart';
import 'package:leetcode_guard/guard/lock_step_back.dart';
import 'package:leetcode_guard/guard/lock_turn.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

Claim _claim(String app, int rank, List<Object?> kind) => Claim(
  app: app,
  rank: rank,
  pid: 1,
  started: 's',
  grab: kind[0]! as String,
  disableVt: kind[1]! as bool,
  instanceId: app,
);

/// An arbiter that finds [others] and says what is asked of it.
class _Arbiter extends Arbiter {
  new(String folder, this.did)
    : super(
        'leetcode_guard',
        rankLeetcodeGuard,
        grab: 'global',
        disableVt: true,
        runtimeDir: folder,
      );

  final List<String> did;
  List<Claim> others = [];

  @override
  List<Claim> live() => [claim, ...others];

  @override
  void setGrabHeld({required bool held}) =>
      did.add('held ${held ? 'True' : 'False'}');

  @override
  void dropHolder() => did.add('drop');

  @override
  bool acquireHolder() {
    did.add('acquire');
    return true;
  }
}

void main() {
  test('compares how firmly two apps lock as Python does', () {
    for (final row in golden('claim_strengths').cast<Json>()) {
      final one = _claim('a', 1, row['one']! as List<Object?>);
      final other = _claim('b', 1, row['other']! as List<Object?>);
      expect(one.atLeastAsStrongAs(other), row['strong'], reason: '$row');
    }
  });

  test('gives way and comes back as Python does', () async {
    final log = catchLog();
    for (final run in golden('step_back').cast<Json>()) {
      final did = <String>[];
      final arbiter = _Arbiter(tempHome().home, did);
      var now = Duration.zero;
      var armed = true;
      final lock = StepBack(
        arbiter,
        armed: () => armed,
        hide: () async => did.add('hide'),
        rearm: () async => did.add('rearm'),
        uptime: () => now,
      );
      for (final step in (run['steps']! as List).cast<Json>()) {
        now = Duration(milliseconds: ((step['at']! as num) * 1000).round());
        armed = step['armed']! as bool;
        arbiter.others = [
          for (final other in (step['others']! as List).cast<List<Object?>>())
            _claim(other[0]! as String, other[1]! as int, other.sublist(2)),
        ];
        await lock.tick();
        expect(
          {'did': did, 'log': log, 'suspended': lock.suspended},
          {
            for (final key in ['did', 'log', 'suspended']) key: step[key],
          },
          reason: '$step',
        );
        did.clear();
        log.clear();
      }
    }
  });

  test('tries again after a failure, and never twice at once', () async {
    final log = catchLog();
    final did = <String>[];
    final arbiter = _Arbiter(tempHome().home, did)
      ..others = [
        _claim('wake_alarm', 300, ['global', true]),
      ];
    var broken = true;
    final gate = Completer<void>();
    final lock = StepBack(
      arbiter,
      armed: () => true,
      hide: () async => throw StateError('no window'),
      rearm: () async {
        if (broken) throw StateError('no i3');
        did.add('rearm');
        await gate.future;
      },
    );
    await lock.tick();
    expect(did, ['held False', 'drop']);
    expect(lock.suspended, isTrue);
    expect(log.last, contains('no window'));
    arbiter.others = [];
    await lock.tick();
    expect(log.last, contains('no i3'));
    expect(lock.suspended, isTrue);
    broken = false;
    did.clear();
    final first = lock.tick();
    await lock.tick();
    gate.complete();
    await first;
    expect(did, ['acquire', 'rearm']);
    expect(lock.suspended, isFalse);
  });

  test('a claim says whether the screen is held, and is never empty', () {
    final folder = tempHome().home;
    Arbiter arbiter() => Arbiter(
      'leetcode_guard',
      rankLeetcodeGuard,
      grab: 'global',
      disableVt: true,
      runtimeDir: folder,
    );
    final mine = arbiter()
      ..publish()
      ..acquireHolder();
    addTearDown(mine.release);
    final claim = File(mine.claimPath);
    final holder = File('$folder/holder.lock');
    final size = claim.lengthSync();
    for (final held in [true, true, false]) {
      mine.setGrabHeld(held: held);
      expect(mine.live().single.grabHeld, held);
      expect(Claim.fromJson(holder.readAsStringSync())!.grabHeld, held);
      expect(claim.lengthSync(), size);
    }
    mine.dropHolder();
    expect(mine.live(), hasLength(1));
    final other = arbiter();
    addTearDown(other.release);
    expect(other.acquireHolder(), isTrue);
  });

  test('a claim that cannot be written is logged and nothing more', () {
    final log = catchLog();
    final mine = Arbiter(
      'leetcode_guard',
      rankLeetcodeGuard,
      grab: 'global',
      disableVt: true,
      runtimeDir: tempHome().home,
    )..publish();
    addTearDown(mine.release);
    Process.runSync('chmod', ['400', mine.claimPath]);
    mine.setGrabHeld(held: true);
    expect(log.single, contains('could not rewrite claim file in place'));
    expect(mine.claim.grabHeld, isTrue);
  });
}
