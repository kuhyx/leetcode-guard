import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/projection.dart';
import 'package:leetcode_guard/guard/projection_text.dart';
import 'package:test/test.dart';

import 'golden.dart';

Progress? _progressOf(dynamic spec) {
  if (spec == null) return null;
  final [solved as List, total as List, stamp as List] = spec as List;
  Map<String, int> counts(List<dynamic> of) => {
    for (final (index, name) in difficulties.indexed) name: of[index] as int,
  };
  final [y, mo, d, h, mi, s] = stamp.cast<int>();
  return Progress(
    solved: counts(solved),
    total: counts(total),
    fetchedAt: DateTime(y, mo, d, h, mi, s).millisecondsSinceEpoch / 1000,
  );
}

void main() {
  test('dates, standings and projections read as in Python', () {
    catchLog();
    for (final row in golden('projection')) {
      switch (row as Map<String, dynamic>) {
        case {'parse': final String text, 'day': final Object? day}:
          expect(parseTarget(text)?.key, day, reason: text);
        case {
          'today': final String today,
          'day': final String day,
          'text': final String text,
        }:
          final target = defaultTarget(Day.parse(today)!);
          expect(target.key, day);
          expect(formatTarget(target), text);
        case {'standing': final Object? spec, 'lines': final List<dynamic> l}:
          expect(progressLines(_progressOf(spec)), l);
        case {'spec': final List<dynamic> spec}:
          _check(row, spec);
      }
    }
  });

  test('an unreadable date is logged, and nobody is sick by default', () {
    final log = catchLog();
    expect(parseTarget('soon'), isNull);
    expect(log.single, "ignoring an unparsable target date 'soon'");
    final day = Day(2026, 12, 25);
    final position = Position(
      today: day,
      chargedToday: false,
      available: 0,
      debtOutstanding: 0,
    );
    final result = project(day, position, isFree: (_) => false, progress: null);
    expect(result.sickDays, 0);
    expect(result.baseCost, dayCost(day));
  });
}

void _check(Map<String, dynamic> row, List<dynamic> spec) {
  final [
    String today,
    String target,
    bool charged,
    int banked,
    int debt,
    List<dynamic> free,
    List<dynamic> sick,
    int? base,
  ] = spec;
  final day = Day.parse(today)!;
  Set<String> keys(List<dynamic> offsets) => {
    for (final offset in offsets) day.plus(offset as int).key,
  };
  final freeDays = keys(free);
  final sickDays = keys(sick);
  final progress = _progressOf(row['progress']);
  final result = project(
    Day.parse(target)!,
    Position(
      today: day,
      chargedToday: charged,
      available: banked,
      debtOutstanding: debt,
      isSick: (d) => sickDays.contains(d.key),
    ),
    isFree: (d) => freeDays.contains(d.key),
    progress: progress,
    costOf: base == null ? dayCost : (d) => dayCost(d, base: base),
  );
  expect(result.firstDay.key, row['firstDay']);
  expect([result.gatedDays, result.freeDays, result.sickDays], row['counts']);
  expect([result.baseCost, result.required, result.rulesDemand], row['money']);
  expect([result.repaidByRules, result.debtLeftByRules], row['debt']);
  expect(result.projected, row['projected']);
  expect(projectionLines(result, progress), row['lines']);
}
