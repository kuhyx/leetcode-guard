import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/theory_pool.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_held.dart';
import 'package:leetcode_guard/guard/unit_view.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'theory_test.dart' show pathOf;

/// JSON so deep that whoever walks through it runs out of stack.
final String _deep =
    '{"detail": {"at": ${'[' * 200000}${']' * 200000}}, "hmac": "0"}';

UnitView _view(GuardFiles home) => UnitView.read(
  files: home,
  key: goldenKey,
  curriculum: Curriculum.load('${home.home}/curriculum.json'),
  day: Day(2026, 12, 24),
);

List<String>? _pair(ModuleKey? key) => key == null ? null : [key.$1, key.$2];

/// Everything Python's two records say.
Map<String, Object?> _fields(UnitView view) => {
  'unit': view.unit,
  'phase': view.phase.name,
  'cards_taught': view.cardsTaught,
  'cards_total': view.cardsTotal,
  'lessons_ready': view.lessonsReady,
  'minutes_per_credit': minutesPerCredit,
  'theory_minutes_today': view.minutesToday ?? 0,
  'solved': view.solved,
  'total': view.total,
  'learn_target': _pair(view.learnTarget),
  'rework_target': _pair(view.reworkTarget),
  'review_targets': [for (final key in view.reviewTargets) _pair(key)],
  'cards_unreviewed': view.cardsUnreviewed,
  'cards_flagged': view.cardsFlagged,
  'step': view.step.name,
  'fix_card': view.fixCard,
  'source': view.source.name,
  'minutes': view.minutesToday,
};

/// The homes of the golden cases, each with what Python shows of it.
Iterable<(GuardFiles, Map<String, Object?>)> _cases() sync* {
  final rows = golden('unit_view').cast<Map<String, Object?>>();
  for (var at = 0; at < rows.length; at += 3) {
    final home = tempHome();
    (rows[at]['files']! as Map<String, Object?>).forEach(
      (name, text) => put(pathOf(home, name), text!),
    );
    (rows[at + 1]['files']! as Map<String, Object?>).forEach(
      (name, text) => put('${home.tutor}/$name', text!),
    );
    yield (home, rows[at + 2]);
  }
}

void main() {
  test('the unit is shown as in Python', () {
    catchLog();
    for (final (index, (home, python)) in _cases().indexed) {
      expect(_fields(_view(home)), python, reason: 'case $index');
    }
  });

  test('a card marked as wrong is the one to correct', () {
    catchLog();
    final (home, python) = _cases().firstWhere(
      (one) => one.$2['source'] == 'live' && one.$2['phase'] == 'theory',
    );
    final [subject, module] = (python['learn_target']! as List).cast<String>();
    put('${home.tutor}/$heldFile', {
      'version': 1,
      'subjects': {
        subject: {
          module: {
            'flagged': ['c4', 'c5'],
          },
        },
      },
    });
    final view = _view(home);
    expect((view.step, view.fixCard), (Step.edit, 'c4'));
    expect((view.cardsUnreviewed, view.cardsFlagged), (0, 2));
  });

  test('a mistake shows the last signed phase, and then none', () {
    final log = catchLog();
    final (home, _) = _cases().firstWhere(
      (one) =>
          one.$2['source'] == 'held' ||
          (one.$2['source'] == 'live' && one.$2['minutes'] != null),
    );
    put('${home.tutor}/${TutorFiles.moduleState}', '{"entries": [$_deep]}');
    final held = _view(home);
    expect(held.source, UnitSource.held);
    expect(log.last, startsWith('unit view failed'));
    put(home.phase, _deep);
    final none = _view(home);
    expect((none.source, none.phase), (UnitSource.unknown, Phase.none));
    expect(none.unit, isEmpty);
    expect(log.last, startsWith('last signed phase unreadable'));
  });
}
