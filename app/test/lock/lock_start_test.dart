import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/guard/breakglass.dart';
import 'package:leetcode_guard/guard/evening.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/lock_claims.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/lock_turn.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:leetcode_guard/guard/study_restart.dart';
import 'package:leetcode_guard/hold/i3_scene.dart';
import 'package:leetcode_guard/lock/lock_start.dart';
import 'package:leetcode_guard/lock/lock_window.dart';
import 'package:leetcode_guard/lock/vt_switch.dart';

import '../guard/golden.dart';
import '../guard/home.dart';
import '../guard/lock_after.dart';
import '../guard/lock_fakes.dart';
import '../guard/lock_rig.dart' show rigPool, settle;
import 'fake_screen.dart';

/// An arbiter in a folder of its own, with [others] next to it.
class _Arbiter extends Arbiter {
  new(String folder, {required bool real})
    : super(
        'leetcode_guard',
        rankLeetcodeGuard,
        grab: real ? 'global' : 'local',
        disableVt: real,
        runtimeDir: folder,
      );

  List<Claim> others = [];
  bool broken = false;

  @override
  void publish() {
    if (broken) throw const FileSystemException('full');
    super.publish();
  }

  @override
  List<Claim> live() => [claim, ...others];
}

const Claim _workout = Claim(
  app: 'workout_locker',
  rank: 500,
  pid: 1,
  started: '2026-08-10T12:00:00+00:00',
  grab: 'global',
  disableVt: true,
  instanceId: 'workout',
);

class _Bench {
  new({this.kind = RunKind.production}) {
    put('${home.home}/key', 'secret');
  }

  final RunKind kind;
  final GuardFiles home = tempHome();
  final screen = FakeScreen();
  final later = Later();
  final stop = StreamController<void>();
  final synced = <String>[];
  final pushed = <String>[];
  final repeats = <Duration, List<void Function(Timer)>>{};
  final drawn = <LockWindow>[];
  final looks = <I3Scene>[];
  bool broken = false;

  /// The slugs LeetCode lists as solved a moment from now; null is no answer.
  List<String>? solved;
  late _Arbiter arbiter;
  int? code;

  late final LockStart start = LockStart(
    screen: () => screen,
    files: home,
    curriculum: '${home.home}/no curriculum.json',
    keyFile: '${home.home}/key',
    sync: (path) async => synced.add(path),
    push: (path) async => pushed.add(path),
    scene: () async {
      const scene = I3Scene(windows: [], workspace: '1', mode: 'default');
      looks.add(scene);
      return scene;
    },
    stop: stop.stream,
    onWindow: drawn.add,
    arbiter: ({required real}) =>
        arbiter = _Arbiter(home.home, real: real)..broken = broken,
    vt: () => VtSwitch(
      run: (program, args) async => 'options: srvrkeys:none\n',
      devices: () => 'keyboard',
    ),
    which: (name) => name == 'xdg-open' ? '/bin/true' : null,
    marker: StudyMarker({'XDG_RUNTIME_DIR': home.home}),
    timing: const QueueTiming(
      grace: Duration.zero,
      poll: Duration(milliseconds: 1),
    ),
    repeat: (pause, body) {
      repeats.putIfAbsent(pause, () => []).add(body);
      return Timer.periodic(const Duration(days: 1), body);
    },
  );

  LockWindow get window => start.window!;

  /// Shows the lock; [code] is set once it has let go.
  Future<void> show({bool preview = false, bool resumeStudy = false}) async {
    final deps = fakeDeps(
      files: home,
      pool: rigPool,
      later: later,
      key: goldenKey,
      post: _post,
      preview: preview,
      writeLedger: !preview,
      resumeStudy: resumeStudy,
      syncOnClose: kind != RunKind.demo,
    );
    unawaited(start.show(deps, kind).then((given) => code = given));
    await settle();
  }

  Future<Answer> _post(String query, Map<String, dynamic> variables) async {
    final solved = this.solved;
    if (query != recentAcQuery || solved == null) {
      return const Answer(transportError: 'x');
    }
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return Answer(
      data: {
        'recentAcSubmissionList': [
          for (final (n, slug) in solved.indexed)
            {
              'id': '${n + 1}',
              'title': slug,
              'titleSlug': slug,
              'timestamp': '${now + 5}',
              'lang': 'python3',
            },
        ],
      },
    );
  }

  /// One look for a stronger lock.
  Future<void> look() async {
    final timer = Timer(Duration.zero, () {});
    repeats[const Duration(seconds: 1)]!.single(timer);
    await settle();
  }

  /// Asks the process to end.
  Future<void> end() async {
    stop.add(null);
    await settle();
  }
}

void main() {
  test('a real lock takes the screen and gives it back when stopped', () async {
    final bench = _Bench();
    await bench.show();
    expect(bench.drawn, [bench.window]);
    expect(bench.window.model, isNotNull);
    expect(bench.screen.shown, isTrue);
    expect(bench.window.guard.held, isTrue);
    expect(bench.arbiter.claim.grab, 'global');
    expect(File(bench.arbiter.claimPath).existsSync(), isTrue);
    expect(bench.window.hooks.onClose, isNull);
    expect(bench.window.hooks.onEndEvening, isNull);
    expect(bench.window.hooks.stop, stopCommand);

    await bench.end();
    expect(bench.code, 0);
    expect(bench.screen.shown, isFalse);
    expect(File(bench.arbiter.claimPath).existsSync(), isFalse);
    expect(bench.synced, [bench.home.ledger]);
  });

  test('a lock whose claim cannot be written locks anyway', () async {
    final bench = _Bench()..broken = true;
    await bench.show();
    expect(bench.screen.shown, isTrue);
    expect(bench.window.guard.held, isTrue);
    await bench.end();
    expect(bench.code, 0);
  });

  test('a restart in study mode does not cover the exercise', () async {
    final bench = _Bench();
    await bench.show(resumeStudy: true);
    expect(bench.window.guard.armed, isFalse);
    expect(bench.window.model, isNotNull);
    bench.window.hooks.onBack!();
    await settle();
    expect(bench.window.guard.armed, isTrue);
    await bench.end();
    expect(bench.code, 0);
  });

  test('steps back for a stronger lock and comes back after it', () async {
    final bench = _Bench();
    await bench.show();
    bench.arbiter.others = [_workout];
    await bench.look();
    expect(bench.screen.shown, isFalse);
    expect(bench.window.guard.armed, isFalse);
    bench.arbiter.others = [];
    await bench.look();
    expect(bench.screen.shown, isTrue);
    expect(bench.window.guard.held, isTrue);
    await bench.end();
  });

  test('a demo can be closed and holds nothing', () async {
    final bench = _Bench(kind: RunKind.demo);
    await bench.show();
    expect(bench.arbiter.claim.grab, 'local');
    expect(bench.screen.asked, isNot(contains('grab')));
    // A demo must not tick them.
    bench.window.hooks.view.ticks!.keep('two-sum', 1);
    expect(File(bench.home.solveSteps).existsSync(), isFalse);
    bench.window.hooks.onClose!();
    await settle();
    expect(bench.code, 0);
    expect(bench.synced, isEmpty);
  });

  test('a preview can be closed whatever the kind', () async {
    final bench = _Bench();
    await bench.show(preview: true);
    expect(bench.arbiter.claim.grab, 'local');
    bench.window.hooks.onClose!();
    await settle();
    expect(bench.code, 0);
  });

  test('the evening lock ends the chain by its own code', () async {
    final bench = _Bench(kind: RunKind.evening);
    await bench.show();
    expect(bench.window.hooks.stop, eveningStopCommand);
    expect(bench.window.hooks.onClose, isNull);
    bench.window.hooks.onEndEvening!();
    await settle();
    expect(bench.code, exitEndEvening);
  });

  test('the buttons reach the lock', () async {
    final bench = _Bench();
    await bench.show();
    final view = bench.window.hooks.view;
    view.onReveal!(4);
    // The real lock keeps his ticks, for the next day.
    view.ticks!.keep('two-sum', 1);
    expect(File(bench.home.solveSteps).existsSync(), isTrue);
    // Not on the problems yet: these two say so and leave the lock up.
    view.onRework!('slug');
    view.onLearn!('/learn/nothing');
    await settle();
    expect(bench.window.guard.armed, isTrue);
    view.onEscape!();
    view.onOpen!('/review/none');
    await settle();
    await bench.end();
    expect(bench.code, 0);
  });

  test('an opened problem is watched, and its solve is pushed', () async {
    final bench = _Bench();
    await bench.show();
    bench.window.hooks.view.onOpen!('https://leetcode.com/problems/slug-one/');
    await settle();
    expect(bench.window.guard.armed, isFalse);
    expect(bench.looks, isNotEmpty);

    bench.solved = ['slug-one'];
    await bench.later.pass(const Duration(minutes: 2));
    await settle();
    expect(bench.pushed.toSet(), {bench.home.ledger});
    await bench.end();
    expect(bench.code, 0);
  });

  test('the claim of a demo is weaker than a real one', () {
    final real = ownArbiter(real: true).claim;
    final demo = ownArbiter(real: false).claim;
    expect(real.disableVt, isTrue);
    expect(demo.disableVt, isFalse);
    expect(demo.atLeastAsStrongAs(real), isFalse);
  });
}
