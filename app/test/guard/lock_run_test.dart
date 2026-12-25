import 'dart:io';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/instance.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/screen_hold.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

/// Every file of [home] that Python's row lists too.
Map<String, String> _files(String home) => {
  for (final top in ['.local', '.config', 'plan'])
    if (Directory('$home/$top') case final folder when folder.existsSync())
      for (final file in folder.listSync(recursive: true).whereType<File>())
        if (!file.path.endsWith('.lock'))
          file.path.substring(home.length + 1): file.readAsStringSync(),
};

/// One run of the command in the home of one golden row.
class _Run {
  new(this.row) {
    for (final MapEntry(:key, :value) in (row['files']! as Json).entries) {
      put('$root/$key', value! as String);
    }
    put('$root/key', 'secret');
    if (row['stamp'] case final String stamp) put('$root/stamp', stamp);
  }

  final Json row;
  final GuardFiles home = tempHome();
  final steps = <Object>[];
  final out = StringBuffer();
  final err = StringBuffer();
  Duration slept = Duration.zero;
  LockDeps? deps;
  Json? shown;

  String get root => home.home;

  Future<Answer> _post(String query, Json variables) async {
    final name = RegExp(r'query (\w+)').firstMatch(query)![1]!;
    steps.add([name, variables]);
    final said = (row['network']! as Json)[name]! as Json;
    return Answer(
      data: said['data'] as Json?,
      errors: [
        for (final one in said['errors'] as List<dynamic>? ?? const [])
          one as String,
      ],
      transportError: said['transport'] as String?,
    );
  }

  String _inHome(String path) => path.substring(root.length + 1);

  Future<int> _window(LockDeps deps, RunKind kind) async {
    final view = deps.phase!();
    steps
      ..add(['window', kind.name])
      ..add(['run']);
    this.deps = deps;
    shown = {
      'ledger': _inHome(deps.ledgerPath),
      'escape': _inHome(deps.escapePath),
      'username': deps.username,
      'auth': deps.auth.note,
      'pool': [for (final one in deps.pool.problems) one.slug],
      'source': deps.pool.source.label,
      'notes': deps.pool.notes,
      'probe': [for (final one in deps.probe.submissions) one.slug],
      'reason': deps.probe.reason,
      'sync_on_close': deps.syncOnClose,
      'nudge_port': deps.nudgePort,
      'resume': deps.resumeStudy,
      'hold': deps.hold != null,
      'unit': [view.unit, view.phase.name, view.solved, view.total],
    };
    return 10;
  }

  Future<int> go() => cmdLock(
    RunParts(
      files: home,
      paths: (
        delayed: (
          checks: '$root/plan/checks.json',
          curriculum: '$root/plan/curriculum.json',
          tutor: home.tutor,
          seen: home.data('delayed_checks_seen.json'),
        ),
        phase: home.phase,
      ),
      key: goldenKey,
      keyFile: '$root/key',
      nightStamp: '$root/stamp',
      ask: () =>
          (post: _post, signIn: const SignIn('auth note'), username: 'kuhy'),
      waitForX: (timeout) async {
        steps.add(['x', timeout?.inSeconds]);
        return row['x']! as bool;
      },
      sync: (ledger) async {
        steps.add(['sync', _inHome(ledger)]);
        if (row['synced'] case final String text) put(ledger, text);
      },
      wasStudying: (day) {
        steps.add(['marker', day.key]);
        return row['studying']! as bool;
      },
      showLock: _window,
      hold: ExerciseHold('$root/hold'),
      clock: () => DateTime.fromMillisecondsSinceEpoch(row['now']! as int),
      sleep: (time) async => slept += time,
      display: ':7',
      out: out,
      err: err,
    ),
    RunKind.values.byName(row['kind']! as String),
  );
}

void main() {
  test('one run goes as in Python, step by step', () async {
    catchLog();
    final kinds = <String>{};
    for (final (number, row) in golden('run').cast<Json>().indexed) {
      final run = _Run(row);
      final other = row['busy']! as bool
          ? takeInstance(run.home.data('instance.lock'))
          : null;
      final code = await run.go();
      other?.release();
      final why = 'row $number, ${row['kind']}';
      expect(run.steps, row['steps'], reason: why);
      expect(
        [code, '${run.out}', '${run.err}'],
        [row['code'], row['out'], row['err']],
        reason: why,
      );
      expect(run.slept.inSeconds, row['slept'], reason: why);
      expect(run.shown, row['deps'], reason: why);
      final before = row['files']! as Json;
      final after = {...before, ...row['after']! as Json}
        ..removeWhere((name, text) => text == null);
      expect(_files(run.root), after, reason: why);
      if (run.deps != null) kinds.add(row['kind']! as String);
    }
    expect(kinds, {'demo', 'production', 'evening'});
  });

  test('a demo has an outage history of its own', () async {
    // Python's demo counts its outages into the real history.
    catchLog();
    final names = <String, String>{};
    for (final row in golden('run').cast<Json>()) {
      if (row['deps'] == null) continue;
      final run = _Run(row);
      await run.go();
      names[row['kind']! as String] = run.deps!.incidentPath.split('/').last;
    }
    expect(names, {
      'demo': 'network_incidents_demo.json',
      'production': 'network_incidents.json',
      'evening': 'network_incidents.json',
    });
  });

  test('the instance is free again after a run', () async {
    catchLog();
    final row = golden('run').cast<Json>().firstWhere(
      (row) => row['kind'] == 'production' && row['deps'] != null,
    );
    final run = _Run(row);
    expect(await run.go(), 0);
    expect(takeInstance(run.home.data('instance.lock')), isNotNull);
  });
}
