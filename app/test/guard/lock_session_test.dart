import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_extras.dart';
import 'package:leetcode_guard/guard/lock_phase.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/lock_work.dart';
import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/submission.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'lock_fakes.dart';
import 'lock_ledger.dart';
import 'lock_rig.dart';

/// The charge each golden run must end with, written once.
const paidBy = {
  'solve': ['leetcode'],
  'outage': ['leetcode-outage'],
  'incident': ['network-incident'],
  'escape': ['escape'],
  'back online': <String>[],
  'evening paid': ['leetcode'],
  'evening held': ['leetcode-outage'],
  'tomorrow': ['leetcode'],
};

/// Another process credits the same file.
Future<void> external(Rig rig, List<String> ids) async {
  final deps = fakeDeps(files: rig.home, key: goldenKey, now: rig.now);
  LockWork(deps, RunState(demo: false, started: Duration.zero)).prepare(
    SolveProbe.known([
      for (final (n, id) in ids.indexed)
        AcSubmission(
          id: id,
          title: 'T $id',
          slug: 'slug-$id',
          timestamp: 1786350000 + n,
          lang: 'python3',
        ),
    ], 'list'),
    PhaseReader(deps, demo: false),
  );
}

Future<void> apply(Rig rig, List<dynamic> op) async {
  List<String>? ids() => (op[1] as List?)?.cast<String>();
  switch (op.first) {
    case 'poll':
      await rig.poll(ids());
    case 'wait':
      await rig.wait(Duration(seconds: op[1] as int));
    case 'diagnose':
      rig.verdict = switch (op[1]) {
        'REMOTE_OUTAGE' => NetworkVerdict.remoteOutage,
        'LOCAL_OFFLINE' => NetworkVerdict.localOffline,
        _ => NetworkVerdict.online,
      };
    case 'escape':
      rig.session.openEscape();
    case 'grant':
      rig.window.grant();
      await settle();
    case 'credit':
      if (!rig.session.released) await rig.later.pass(creditPoll);
      await settle();
    case 'external':
      await external(rig, ids()!);
    default:
      fail('unknown step $op');
  }
}

const creditPoll = Duration(seconds: 3);

void main() {
  final cases = golden('session_lock').cast<Map<String, dynamic>>();

  test('the golden has every way out', () {
    expect(cases.map((row) => row['name']), paidBy.keys);
  });

  for (final row in cases) {
    final name = row['name'] as String;
    test('$name goes as in Python', () async {
      catchLog();
      final kind = row['kind'] as String;
      final steps = (row['steps'] as List).cast<Map<String, dynamic>>();
      final rig = Rig(
        kind: switch (kind) {
          'evening' => RunKind.evening,
          'tomorrow' => RunKind.demo,
          _ => RunKind.production,
        },
        preview: kind == 'tomorrow',
        ledger: ledgerHere(steps.first['ledger'] as String),
      );
      await rig.arm();
      Map<String, dynamic>? atRelease;
      for (final (index, step) in steps.indexed) {
        final op = step['op'] as List;
        if (index > 0) await apply(rig, op);
        // Python goes on writing and repainting while the unlocked screen
        // lingers; here nothing changes after the release (deliberate).
        final want = atRelease ?? step;
        final reason = 'step $index $op';
        final model = rig.session.model;
        expect(rig.text, ledgerHere(want['ledger'] as String), reason: reason);
        expect(model.unlocked, want['unlocked'], reason: reason);
        expect(model.showEscape, want['escape'], reason: reason);
        expect(model.notes, want['notes'], reason: reason);
        expect(
          model.problems.map((line) => line.slug),
          want['slugs'],
          reason: reason,
        );
        expect(rig.session.run.closed, step['closed'], reason: reason);
        expect(
          rig.session.poller.state.consecutiveUnverifiable,
          want['blind'],
          reason: reason,
        );
        expect(
          [
            for (final event in rig.window.events)
              if (event.startsWith('form ')) event.substring(5),
          ],
          step['forms'],
          reason: reason,
        );
        if (step['unlocked'] == true) atRelease ??= step;
      }
      final ledger = rig.text;
      final released = rig.session.released;
      expect(rig.charges, paidBy[name]);
      await rig.poll(['three', 'two', 'one', 'old']);
      await rig.wait(const Duration(minutes: 1));
      if (released && kind != 'tomorrow') {
        expect(rig.text, ledger, reason: 'written after the release');
        expect(rig.code, 0);
        expect(rig.window.events.where((e) => e == 'close'), hasLength(1));
      }
      await rig.session.close();
      if (released) expect(rig.charges, paidBy[name]);
      // A tomorrow run never writes: the rows are the other process's.
      if (kind == 'tomorrow') expect(rig.writes, 0);
    });
  }

  test('nothing is turned on that was not given', () {
    const extras = LockExtras();
    expect(extras.curriculum, isNull);
    expect(extras.takeTurn, isNull);
  });
}
