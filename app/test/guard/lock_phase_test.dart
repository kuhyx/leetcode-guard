import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/lock_phase.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_held.dart';
import 'package:leetcode_guard/guard/unit_view.dart';
import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:leetcode_guard/guard/view_rows.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'lock_fakes.dart';

/// Stacks before arrays, as the golden pools name their problems' units.
const _blocks = Blocks(
  Curriculum([
    Unit(id: 'arrays', tags: {'arrays'}),
    Unit(id: 'stacks', tags: {'stacks'}),
  ]),
  <Theory>[],
);

PoolResolution _pool(List<dynamic>? units) => PoolResolution(
  problems: [
    for (final unit in units ?? const <dynamic>[])
      Problem(
        slug: 's',
        difficulty: 'Easy',
        acceptance: 1,
        topics: [unit as String],
      ),
  ],
  source: PoolSource.cache,
  notes: const [],
  blocks: units == null ? null : _blocks,
);

class _Watch implements ReviewWatch {
  String answer = 'due';

  @override
  DueRead read(List<(String, String)> targets, int now) => answer == 'raise'
      ? throw StateError('unreadable')
      : DueRead(DueStatus.values.byName(answer));

  @override
  TutorFiles get tutor => throw UnimplementedError();
}

List<Object?> _keys(List<(String, String)> keys) => [
  for (final (subject, module) in keys) [subject, module],
];

void main() {
  test('demo screens as in Python', () {
    for (final row in golden(
      'session_demo_phase',
    ).cast<Map<String, dynamic>>()) {
      final view = demoPhase(
        row['name'] as String,
        _pool(row['units'] as List<dynamic>?),
      );
      final expected = row['view'] as Map<String, dynamic>?;
      if (expected == null) {
        expect(view, isNull);
        continue;
      }
      final learn = view!.learnTarget;
      final rework = view.reworkTarget;
      expect({
        'unit': view.unit,
        'phase': view.phase.name,
        'taught': view.cardsTaught,
        'cards': view.cardsTotal,
        'ready': view.lessonsReady,
        'minutes': view.minutesToday,
        'solved': view.solved,
        'total': view.total,
        'learn': learn == null ? null : [learn.$1, learn.$2],
        'rework': rework == null ? null : [rework.$1, rework.$2],
        'review': _keys(view.reviewTargets),
      }, expected);
      expect(
        [
          view.source,
          view.cardsUnreviewed,
          view.cardsFlagged,
          view.step,
          view.fixCard,
        ],
        [UnitSource.live, null, null, Step.learn, null],
      );
    }
  });

  test('a run of reads as in Python', () {
    catchLog();
    final watch = _Watch();
    var tutor = true;
    late Map<String, dynamic> row;
    final reader = PhaseReader(
      fakeDeps(
        phase: () {
          final unit = row['unit'] as String?;
          // Python's source may also answer nothing: the same "keep the last".
          if (unit == null || unit == 'raise') throw StateError('unreadable');
          return FakeUnit(unit, Phase.values.byName(row['phase'] as String), [
            if (row['targets'] as bool) ('s', unit),
          ]);
        },
      ),
      demo: false,
      environment: const {},
      which: (_) => tutor ? '/tutor' : null,
      watch: watch,
    );
    for (final next in golden('session_phase').cast<Map<String, dynamic>>()) {
      row = next;
      watch.answer = row['due'] as String;
      tutor = row['tutor'] as bool;
      if (row['fall'] as bool) {
        reader
          ..fallOpen()
          ..fallOpen();
      }
      expect(
        [
          reader.refresh(),
          reader.view?.unit,
          reader.review?.status.name,
          reader.fileMatters(),
        ],
        [row['changed'], row['view'], row['review'], row['matters']],
        reason: '$row',
      );
    }
    expect(reader.fileWatch.step(), isFalse);
  });

  test('a demo reads its fixture and never the tutor', () {
    final reader = PhaseReader(
      fakeDeps(pool: _pool(['arrays'])),
      demo: true,
      environment: {demoPhaseEnv: 'solve'},
    );
    expect(reader.refresh(), isTrue);
    expect(reader.review!.status, DueStatus.clear);
    expect(reader.fileMatters(), isFalse);
  });

  test('no phase source leaves the plain list', () {
    final reader = PhaseReader(fakeDeps(), demo: true, environment: const {});
    expect(reader.refresh(), isFalse);
    expect(reader.view, isNull);
  });

  test('the real tutor files and clock', () {
    final log = catchLog();
    for (final preview in [false, true]) {
      final reader = PhaseReader(
        fakeDeps(
          preview: preview,
          phase: () => FakeUnit('a', Phase.solve, [('s', 'a')]),
        ),
        demo: false,
      )..refresh();
      expect(reader.review!.status, DueStatus.unknown);
    }
    expect(log, isNotEmpty);
  });

  test('a clock that throws is cannot check, said once', () {
    final log = catchLog();
    final reader = PhaseReader(
      fakeDeps(
        now: () => throw StateError('clock'),
        phase: () => FakeUnit('a', Phase.solve, [('s', 'a')]),
      ),
      demo: false,
    )..refresh();
    expect(reader.refresh(), isFalse);
    expect(reader.review!.status, DueStatus.unknown);
    expect(log, hasLength(1));
  });

  test('rows to check after a unit change', () {
    ViewModel model(PhaseScreen screen, int rows) => ViewModel(
      headline: '',
      balanceLine: '',
      statusLine: '',
      notes: const [],
      problems: List<ProblemLine>.filled(
        rows,
        const ProblemLine(label: '', url: ''),
      ),
      unlocked: false,
      showEscape: false,
      screen: screen,
    );
    const unit = PhaseScreen(phase: Phase.solve, unit: 'a');
    expect(unitRows(model(unit, 3), changed: true), 3);
    expect(unitRows(model(unit, 40), changed: true), initialRows);
    expect(unitRows(model(unit, 3), changed: false), 0);
    expect(unitRows(model(const PhaseScreen(), 3), changed: true), 0);
    expect(rowBatch, 8);
  });
}
