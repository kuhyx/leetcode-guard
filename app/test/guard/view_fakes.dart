import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_held.dart';
import 'package:leetcode_guard/guard/unit_view.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:leetcode_guard/guard/view_rows.dart';

/// The `(subject, module)` of a golden pair.
ModuleKey? moduleKey(Object? pair) =>
    pair is List ? (pair[0] as String, pair[1] as String) : null;

/// A view with exactly what a golden row says.
class FakeView implements UnitView {
  new(this.row);

  final Map<String, dynamic> row;

  @override
  UnitSource get source => UnitSource.values.byName(row['source'] as String);
  @override
  int? get minutesToday => row['minutes'] as int?;

  @override
  String get unit => row['unit'] as String;
  @override
  Phase get phase => Phase.values.byName(row['phase'] as String);
  @override
  int get solved => row['solved'] as int;
  @override
  int get total => row['total'] as int;
  @override
  int? get cardsTaught => row['cards_taught'] as int?;
  @override
  int? get cardsTotal => row['cards_total'] as int?;
  @override
  bool get lessonsReady => row['lessons_ready'] as bool;
  @override
  ModuleKey? get learnTarget => moduleKey(row['learn_target']);
  @override
  int? get cardsUnreviewed => row['cards_unreviewed'] as int?;
  @override
  int? get cardsFlagged => row['cards_flagged'] as int?;
  @override
  Step get step => Step.values.byName(row['step'] as String);
  @override
  String? get fixCard => row['fix_card'] as String?;
  @override
  ModuleKey? get reworkTarget => moduleKey(row['rework_target']);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A row as the golden files hold it.
List<Object?> lineRow(ProblemLine line) => [
  line.label,
  line.url,
  line.slug,
  line.mark,
  line.difficulty,
  line.delayed,
];

/// A screen as the golden files hold it.
Map<String, Object?> screenRow(PhaseScreen screen) {
  final card = screen.card;
  final review = screen.review;
  final rework = screen.rework;
  return {
    'phase': screen.phase.name,
    'unit': screen.unit,
    'card': card == null
        ? null
        : [
            card.title,
            card.readyMark,
            card.counts,
            card.fraction,
            card.rate,
            card.button,
            card.route,
          ],
    'bar': screen.unitBar,
    'rework': rework == null ? null : [rework.$1, rework.$2],
    'line': review == null ? null : lineRow(reviewLine(review)),
    'count': review?.count,
    'unit_list': screen.unitList,
    'easy_only': screen.easyOnly,
    'rows': screen.rows,
  };
}
