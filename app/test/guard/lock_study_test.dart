import 'dart:async';

import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/focus_sight.dart';
import 'package:leetcode_guard/guard/lock_study.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/study_leash.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'study_fakes.dart';

typedef _Json = Map<String, dynamic>;

class _World {
  new(_Json cfg, {Future<Sight> Function()? look}) {
    final home = tempHome();
    final units = '${home.home}/.config/systemd/user';
    if (cfg['tutor'] == 'elsewhere') {
      put('$units/tutor.service.d/failover.conf', '');
    }
    final events = <String>[];
    hold = cfg['hold'] == true ? FakeHold(events) : null;
    host = FakeHost(home, hold: hold, demo: cfg['demo'] == true, events: events)
      ..remembersStudy = cfg['remembers'] as bool;
    host.screen
      ..down = cfg['suspendOk'] as bool
      ..up = cfg['resumeOk'] as bool;
    hold
      ?..isReady = cfg['ready'] as bool
      ..starts = cfg['holdStarts'] as bool;
    show(cfg['screen'] as List<dynamic>, cfg['due'] as String?);
    study = LockStudy(
      host,
      look: look ?? () async => Sight.onTask,
      marker: FakeMarker(host.events),
      environment: {'XDG_RUNTIME_DIR': home.home},
      which: (name) => switch (name) {
        'xdg-open' when cfg['opener'] == true => '/bin/xdg-open',
        'tutor' when cfg['tutor'] == 'here' => '/bin/tutor',
        _ => null,
      },
      spawn: (command) async {
        final tutor = command.contains('--route');
        host.events.add('${tutor ? 'tutor' : 'open'} ${command.last}');
        if (cfg[tutor ? 'tutorOk' : 'openOk'] != true) throw StateError('no');
        if (!tutor) return Child();
        launched = Completer<int>();
        return Child(launched!.future);
      },
    );
  }

  late final FakeHost host;
  late final FakeHold? hold;
  late final LockStudy study;
  Completer<int>? launched;

  void show(List<dynamic> screen, String? due) {
    final [phase, unit, review, rework] = screen;
    host
      ..model = modelOf(
        PhaseScreen(
          phase: Phase.values.byName(phase as String),
          unit: unit as String,
          review: review == true ? const ReviewRow('/review/alg/m1', 2) : null,
          rework: switch (rework) {
            [final String a, final String b] => (a, b),
            _ => null,
          },
        ),
      )
      ..review = due == null
          ? null
          : DueRead(DueStatus.values.byName(due.toLowerCase()));
  }

  Future<Object?> act(List<dynamic> action) async {
    final [name as String, ...args] = action;
    Object? answer;
    switch (name) {
      case 'open':
        await study.openProblem(args[0] as String);
      case 'learn':
        answer = await study.openLearn(args[0] as String);
      case 'rework':
        await study.openRework(args[0] as String);
      case 'back':
        answer = await study.backToLock();
      case 'holdEnds' || 'exits':
        // Nothing was started: nothing can end.
        final end = name == 'exits' ? launched : hold?.last;
        if (end != null && !end.isCompleted) end.complete(args[0] as int);
        await pumpEventQueue();
        host.runPending();
        await pumpEventQueue();
      case 'restart':
        answer = await study.resumeAfterRestart();
      case 'wind':
        await study.windDown();
      case 'screen':
        show(args[0] as List<dynamic>, args[1] as String?);
      case 'learnt':
        await study.returnWhenLearnt();
    }
    return answer;
  }
}

void main() {
  test('every press does what Python does', () async {
    catchLog();
    final rows = golden('study_flows').cast<_Json>();
    final defaults = rows.first['defaults'] as _Json;
    for (final row in rows.skip(1)) {
      final cfg = {...defaults, ...row['cfg'] as _Json};
      final world = _World(cfg);
      for (final step in (row['steps'] as List<dynamic>).cast<_Json>()) {
        final Object? answer;
        try {
          answer = await world.act(step['action'] as List<dynamic>);
        } catch (e) {
          fail('$e ${row['cfg']} ${step['action']} ${world.host.events}');
        }
        expect(
          [answer, world.host.events, world.study.active],
          [step['answer'], step['events'], step['active']],
          reason: '${row['cfg']} ${step['action']}',
        );
        world.host.events.clear();
      }
    }
  });

  group('beyond the flows', () {
    late List<String> log;
    setUp(() => log = catchLog());

    test('the strip is looked at again and painted on a change', () async {
      final world = _direct();
      await world.study.openProblem('https://leetcode.com/problems/a/');
      expect(world.host.screen.paints, 1);
      world.host.runPending();
      expect(world.host.screen.paints, 1);
      world.host.verifying = true;
      world.host.runPending();
      expect(world.host.screen.paints, 2);
      world.study.refreshStrip((hollow: 7, filled: 1));
      expect(world.host.screen.shown!.needed, 7);
      await world.study.backToLock();
      world.host.runPending();
      world.study.refreshStrip();
      expect(world.host.screen.shown, isNull);
    });

    test('the leash locks again', () async {
      final world = _direct(look: () async => Sight.away);
      await world.study.openProblem('https://leetcode.com/problems/a/');
      for (var i = 0; i < 60 && world.study.active; i++) {
        await pumpEventQueue();
        world.host.clock += leashTick;
        world.host.runPending();
      }
      await pumpEventQueue();
      expect(world.study.active, isFalse);
      expect(world.host.events, contains('marker clear'));
    });

    test('a second problem opens without standing down again', () async {
      final world = _direct();
      await world.study.openProblem('https://leetcode.com/problems/a/');
      world.host.events.clear();
      await world.study.openProblem('https://leetcode.com/problems/b/');
      expect(world.host.events, ['open https://leetcode.com/problems/b/']);
    });

    test('a screen that throws leaves the lock up', () async {
      final world = _direct();
      world.host.screen.breaks = true;
      await world.study.openProblem('https://leetcode.com/problems/a/');
      expect(world.study.active, isFalse);
      expect(world.host.events, [
        'suspend',
        'resume',
        'say could not stand the lock down',
      ]);
      expect(log.join(), contains('could not put the lock back'));
    });

    test('a hold is given up even when the screen refuses', () async {
      for (final breaks in [false, true]) {
        final world = _direct(hold: true);
        world.hold!.starts = false;
        await world.study.openProblem('https://leetcode.com/problems/a/');
        world.hold!.starts = true;
        await world.study.openProblem('https://leetcode.com/problems/a/');
        await world.study.backToLock();
        world.host.screen
          ..down = false
          ..breaks = breaks;
        await world.study.session.unhold();
      }
      expect(log.join(), contains('consoles may still be off'));
      expect(log.join(), contains('could not stand the lock down again'));
    });

    test('a launch that raises puts the lock back', () async {
      final world = _direct(hold: true);
      world.hold!.raises = true;
      await world.study.openProblem('https://leetcode.com/problems/a/');
      expect(world.study.active, isFalse);
      expect(world.host.events, containsAllInOrder(['suspend held', 'resume']));
      expect(log.join(), contains('the launch raised'));
    });

    test('a failure in the queue does not stop it', () async {
      final world = _direct();
      final broken = LockStudy(
        world.host,
        look: () async => Sight.onTask,
        marker: FakeMarker(world.host.events),
        which: (name) => throw StateError('which'),
      );
      await expectLater(broken.openProblem('u'), throwsStateError);
      expect(await broken.backToLock(), isFalse);
      expect(log.single, contains('study mode failed'));
    });

    test('nothing happens once the lock is closing', () async {
      final world = _direct();
      await world.study.windDown();
      await world.study.openProblem('https://leetcode.com/problems/a/');
      expect(await world.study.openLearn('/learn/a/b'), isTrue);
      await world.study.openRework('a');
      await world.study.returnWhenLearnt();
      await world.study.windDown();
      expect(await world.study.backToLock(), isFalse);
      expect(await world.study.resumeAfterRestart(), isFalse);
      expect(world.host.events, isEmpty);
    });

    test('finds and starts programs by itself', () async {
      final host = FakeHost(tempHome())..remembersStudy = false;
      final study = LockStudy(host, look: () async => Sight.onTask);
      expect(study.spawn, startInOwnSession);
      expect(study.which, findProgram);
      expect(study.environment, isNull);
      expect(await study.backToLock(), isFalse);
    });
  });
}

_World _direct({bool hold = false, Future<Sight> Function()? look}) => _World({
  'tutor': 'here',
  'hold': hold,
  'demo': false,
  'remembers': true,
  'suspendOk': true,
  'resumeOk': true,
  'ready': true,
  'holdStarts': true,
  'opener': true,
  'openOk': true,
  'tutorOk': true,
  'screen': ['solve', 'u', false, null],
  'due': null,
}, look: look);
