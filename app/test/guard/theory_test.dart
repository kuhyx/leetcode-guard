import 'dart:io';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/theory.dart';
import 'package:leetcode_guard/guard/theory_poll.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_held.dart';
import 'package:leetcode_guard/guard/tutor_minutes.dart';
import 'package:leetcode_guard/guard/unit_finish.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

typedef Json = Map<String, dynamic>;

/// Where a file of a golden case goes.
String pathOf(GuardFiles home, String name) => switch (name) {
  'guard_ledger' => home.ledger,
  'pool_cache' => home.pool,
  'theory_phase' => home.phase,
  'unit_finish' => home.unitFinish,
  'postmortem_dry_run' => home.postmortemPreview,
  'curriculum' => '${home.home}/curriculum.json',
  _ => '${home.tutor}/$name.json',
};

String? textOf(String path) =>
    File(path).existsSync() ? File(path).readAsStringSync() : null;

List<Object?>? fields(PhaseState? state) => state == null
    ? null
    : [
        state.unit,
        state.phase.name,
        state.subject,
        state.modules,
        state.solved,
        state.total,
        state.doneAt,
      ];

/// Every golden case, put together from its five rows.
final List<Json> cases = () {
  final parts = golden('theory').cast<Json>();
  return [
    for (var at = 0; at < parts.length; at += 5)
      {
        'looks': [
          {...parts[at], ...parts[at + 1]},
          {...parts[at + 2], ...parts[at + 3]},
        ],
        ...parts[at + 4],
      },
  ];
}();

/// The first look of every golden case.
final List<Json> firstLooks = [
  for (final row in cases) (row['looks'] as List).first as Json,
];

/// Python's three units.
Curriculum units(GuardFiles home) {
  final path = pathOf(home, 'curriculum');
  put(path, (firstLooks.first['files'] as Json)['curriculum'] as String);
  return Curriculum.load(path)!;
}

void main() {
  final today = Day(2026, 12, 24);
  final later = goldenNow.add(const Duration(minutes: 95));

  test('pays, and writes its files, as Python does', () {
    catchLog();
    for (final (index, row) in cases.indexed) {
      final {'looks': List<dynamic> looks, 'due': List<dynamic> due} = row;
      final home = tempHome();
      for (final (nth, look as Json) in looks.indexed) {
        final reason = 'case $index, look $nth';
        (look['files'] as Json).forEach(
          (name, text) => put(pathOf(home, name), text as String),
        );
        final ledger = Ledger.load(home.ledger, goldenKey);
        final seen = pollTheory(
          ledger,
          files: home,
          key: goldenKey,
          curriculum: Curriculum.load(pathOf(home, 'curriculum')),
          day: today,
          now: DateTime.fromMicrosecondsSinceEpoch(look['now'] as int),
        );
        expect(fields(seen.state), look['state'], reason: reason);
        expect(
          seen.minted.map((entry) => entry.id),
          look['minted'],
          reason: reason,
        );
        expect(seen.minutes, look['minutes'], reason: reason);
        if (seen.state case final state?) {
          expect(
            minutesIntoCredit(ledger, state, seen.minutes, day: today),
            look['into'],
            reason: reason,
          );
        }
        final paid = theoryCredits(ledger, today);
        expect([paid.today, paid.total], look['credits'], reason: reason);
        (look['after'] as Json).forEach(
          (name, text) => expect(
            textOf(pathOf(home, name)),
            text,
            reason: '$reason, $name',
          ),
        );
      }
      const m1 = ('algorithms', 'm1');
      const m2 = ('algorithms', 'm2');
      const m3 = ('algorithms', 'm3');
      final watch = ReviewWatch(TutorFiles(home.tutor, goldenKey));
      final reads = [
        for (final targets in [
          [m1, m2],
          [m3],
          <ModuleKey>[],
        ])
          watch.read(targets, later.millisecondsSinceEpoch),
      ];
      expect(
        [
          for (final DueRead(:status, :count, :target) in reads)
            [
              status.name,
              count,
              if (target case (final subject, final module)?)
                [subject, module]
              else
                null,
            ],
        ],
        due,
        reason: 'case $index',
      );
      final [unit as String, ...texts] = row['preview'] as List;
      for (final (nth, now) in [goldenNow, later].indexed) {
        UnitFinish(
          ledger: Ledger.load(home.ledger, goldenKey),
          curriculum: units(home),
          pool: ProblemPool.load(home.pool, goldenKey),
          files: home,
          key: goldenKey,
          now: now,
        ).preview(unit);
        expect(
          textOf(home.postmortemPreview),
          texts[nth],
          reason: 'case $index, preview $nth',
        );
      }
    }
  });

  test('shows the cards, and what holds a module, as Python does', () {
    catchLog();
    for (final (index, row as Json) in golden('theory_shown').indexed) {
      final home = tempHome();
      (row['files'] as Json).forEach(
        (name, text) => put('${home.tutor}/$name', text as String),
      );
      final tutor = TutorFiles(home.tutor, null);
      final cards = TutorCards(tutor);
      const modules = ['m1', 'm2', 'm4'];
      final reason = 'case $index';
      expect(
        cards.theory(units(home)).map((state) => state.name),
        row['theory'],
        reason: reason,
      );
      expect(
        cards
            .modules('algorithms', modules)
            ?.map((name, seen) => MapEntry(name, [seen.taught, seen.live])),
        row['cards'],
        reason: reason,
      );
      final held = Held.read(tutor, 'algorithms');
      expect(
        held?.map(
          (name, one) => MapEntry(name, [one.step.$1.name, one.step.$2]),
        ),
        row['held'],
        reason: reason,
      );
      final counts = held == null ? null : Held.counts(held, modules);
      expect(
        counts == null ? null : [counts.unreviewed, counts.flagged],
        row['counts'],
        reason: reason,
      );
    }
  });

  test('a log cut inside a letter loses that line only', () {
    final log = catchLog();
    final home = tempHome();
    put('${home.tutor}/subjects/algorithms/cards.json', {
      'a': {'module': 'm1'},
      'b': {'module': 'm1'},
    });
    const good = '{"k":"taught","s":"algorithms","c":"a"}\n';
    File('${home.tutor}/log.jsonl')
        .writeAsBytesSync([...'{"c":"'.codeUnits, 0xc5, 10, ...good.codeUnits]);
    final cards = TutorCards(TutorFiles(home.tutor, null));
    expect(cards.modules('algorithms', ['m1']), {'m1': (taught: 1, live: 2)});
    expect(log.single, startsWith('1 cut lines'));
  });

  test('due cards that cannot be checked are logged once', () {
    final log = catchLog();
    final watch = ReviewWatch(TutorFiles(tempHome().home, goldenKey));
    for (var n = 0; n < 2; n++) {
      expect(watch.read([('s', 'm')], 0).status, DueStatus.unknown);
    }
    expect(log.single, contains('review_due.json'));
  });

  test('a moment no clock can show is on no day', () {
    expect(localDay(1e15), isNull);
  });

  test('without a key no unit row is written', () {
    final log = catchLog();
    final home = tempHome();
    (firstLooks.first['files'] as Json).forEach(
      (name, text) => put(pathOf(home, name), text as String),
    );
    UnitFinish finish(GuardFiles files) => UnitFinish(
      ledger: Ledger(keyReadable: true),
      curriculum: units(home),
      pool: ProblemPool.load(files.pool, null),
      files: files,
      key: null,
      now: goldenNow,
    );
    // Without a key the problem list is not verified either.
    expect(finish(home).record(const PhaseState()), isEmpty);
    expect(log.last, startsWith('no signed problem list'));
    expect(finish(home).record(const PhaseState(unit: 'gone')), isEmpty);
    expect(finish(home).preview('arrays'), isNull);
  });

  test('a mistake costs the credit, never the lock', () {
    final log = catchLog();
    final home = tempHome();
    final look = firstLooks.firstWhere(
      (look) =>
          (look['minted'] as List).isNotEmpty &&
          !(look['files'] as Json).containsKey('unit_finish') &&
          (look['after'] as Json)['unit_finish'] != null,
    );
    (look['files'] as Json).forEach(
      (name, text) => put(pathOf(home, name), text as String),
    );
    // The file of finished units cannot be written over a folder.
    Directory(home.unitFinish).createSync();
    TheoryPoll poll(Ledger ledger) => pollTheory(
      ledger,
      files: home,
      key: goldenKey,
      curriculum: units(home),
      day: today,
      now: goldenNow,
    );
    final seen = poll(Ledger.load(home.ledger, goldenKey));
    expect(seen.minted.map((entry) => entry.id), look['minted']);
    expect(log, contains(startsWith('unit finish not recorded')));
    expect(poll(_BrokenLedger()).state, isNull);
    expect(log.last, startsWith('theory poll failed'));
  });
}

class _BrokenLedger extends Ledger {
  new() : super(keyReadable: true);

  @override
  Set<String> get trustedSolvedSlugs => throw StateError('broken');
}
