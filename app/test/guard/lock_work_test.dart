import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_phase.dart';
import 'package:leetcode_guard/guard/lock_work.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/submission.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'lock_fakes.dart';
import 'lock_ledger.dart';

final _noon = DateTime.utc(2026, 8, 10, 12);

SolveProbe _probe(List<dynamic>? ids) => ids == null
    ? const SolveProbe.unknown('x')
    : SolveProbe.known([
        for (final (n, id) in ids.cast<String>().indexed)
          AcSubmission(
            id: id,
            title: 'T $id',
            slug: 'slug-$id',
            timestamp: 1786350000 + n,
            lang: 'python3',
          ),
      ], 'list');

(LockWork, PhaseReader, List<int>) _work(
  String? start, {
  bool demo = false,
  bool write = true,
  bool mirror = false,
  Post? post,
}) {
  final files = tempHome();
  if (start != null) put(files.ledger, start);
  final deps = fakeDeps(
    files: files,
    now: () => _noon,
    key: goldenKey,
    writeLedger: write,
    probe: _probe(['old']),
    post: post,
  );
  final run = RunState(demo: demo, started: Duration.zero);
  final writes = <int>[];
  final work = LockWork(
    deps,
    run,
    curriculum: '${files.home}/none.json',
    onWrite: () => writes.add(1),
    mirror: mirror,
  );
  return (work, PhaseReader(deps, demo: false), writes);
}

class _BrokenPhases extends PhaseReader {
  new(super.deps) : super(demo: false);

  @override
  PhaseRead readNow() => throw StateError('no disk');
}

void main() {
  final rows = golden('session_work').cast<Map<String, dynamic>>();

  test('credits, verdicts and the file as in Python', () {
    for (final row in rows) {
      final (work, phases, _) = _work(
        ledgerHere(row['start'] as String),
        demo: row['demo'] as bool,
        write: row['write'] as bool,
      );
      for (final step in (row['steps'] as List).cast<Map<String, dynamic>>()) {
        final done = work.prepare(_probe(step['ids'] as List?), phases);
        final counts = done.counts;
        expect(done.gained, step['gained']);
        expect(done.decision!.state.label, step['state']);
        expect(done.decision!.needed, step['needed']);
        expect(
          counts == null ? null : [counts.hollow, counts.filled],
          step['counts'],
        );
        expect(
          File(work.deps.ledgerPath).readAsStringSync(),
          ledgerHere(step['ledger'] as String),
        );
        expect(work.decision(), same(done.decision));
      }
    }
  });

  test('rows another process wrote are kept, and count', () {
    final start = ledgerHere(rows.first['start'] as String);
    final (mine, phases, writes) = _work(start);
    final (other, theirs, _) = _work(start);
    other.prepare(_probe(['one']), theirs);
    File(other.deps.ledgerPath).copySync(mine.deps.ledgerPath);
    final done = mine.prepare(_probe(['two', 'one']), phases);
    expect(done.gained, isTrue);
    expect(done.decision!.state.locked, isFalse);
    expect(writes, isNotEmpty);
    final file = Ledger.load(mine.deps.ledgerPath, goldenKey);
    expect(file.entries.keys, containsAll(['ac:one', 'ac:two']));
    mine.settle(Source.escape);
    expect(mine.ledger.ofKind(Kind.charge), hasLength(1));
  });

  test('a settled day, a mirror, a seed and a broken poll', () async {
    catchLog();
    final (work, phases, writes) = _work(null)..$1.seed();
    expect(work.ledger.has('seen:old') || writes.isNotEmpty, isTrue);
    work.settle(Source.outage);
    expect(work.decision().state.locked, isFalse);
    expect((await work.check()).usable, isFalse);

    final (view, _, _) =
        _work(
            ledgerHere(rows.first['start'] as String),
            write: false,
            mirror: true,
          )
          ..$1.seed()
          ..$1.settle(Source.escape);
    final before = view.ledger;
    view.prepare(_probe([]), phases);
    expect(view.ledger, isNot(same(before)));

    // A failure in the middle leaves the caller to decide again.
    final broken = work.prepare(_probe([]), _BrokenPhases(work.deps));
    expect(broken.decision, isNotNull);
    final (locked, _, _) = _work(ledgerHere(rows.first['start'] as String));
    final failed = locked.prepare(_probe([]), _BrokenPhases(locked.deps));
    expect(failed.decision, isNull);
    expect(locked.decideAndWrite().state.locked, isTrue);

    final (answered, _, _) = _work(null, post: (_, _) async => const Answer());
    expect((await answered.check()).usable, isFalse);
  });
}
