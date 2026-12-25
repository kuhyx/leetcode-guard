import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/projection.dart';
import 'package:leetcode_guard/guard/scenario.dart';
import 'package:leetcode_guard/guard/scenario_text.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('what-ifs are worked and read as in Python', () {
    for (final (index, row as Map) in golden('scenario').indexed) {
      final [
        String today,
        String target,
        int banked,
        int debt,
        List<dynamic> free,
      ] = row['calendar'] as List;
      final day = Day.parse(today)!;
      final freeDays = {for (final n in free) day.plus(n as int).key};
      bool isFree(Day d) => freeDays.contains(d.key);
      final [solved as List, total as List, _] = row['progress'] as List;
      final progress = Progress(
        solved: {
          for (final (i, name) in difficulties.indexed) name: solved[i] as int,
        },
        total: {
          for (final (i, name) in difficulties.indexed) name: total[i] as int,
        },
        fetchedAt: 0,
      );
      final base = row['base'] as int;
      final projection = project(
        Day.parse(target)!,
        Position(
          today: day,
          chargedToday: false,
          available: banked,
          debtOutstanding: debt,
        ),
        isFree: isFree,
        progress: progress,
        costOf: (d) => dayCost(d, base: base),
      );
      final goal = Goal((row['goal'] as Map).cast<String, int>());
      final result = buildScenario(
        base,
        goal,
        progress,
        projection,
        isFree: isFree,
      );
      final reason = 'case $index';
      expect(result.needed, row['needed'], reason: reason);
      expect(result.forced, row['forced'], reason: reason);
      final price = result.exactPrice;
      // Python reduces the fraction; the two must be the same number.
      if (row['price'] case [final int top, final int bottom]) {
        expect(price!.numerator * bottom, top * price.denominator);
      } else {
        expect(price, isNull, reason: reason);
      }
      expect(result.minimalPrice, row['minimal'], reason: reason);
      expect(
        [result.landsOn?.key, result.minimalLandsOn?.key],
        row['days'],
        reason: reason,
      );
      expect(pricesLine(base), row['prices'], reason: reason);
      expect(
        scenarioLines(result, goal, progress),
        row['lines'],
        reason: reason,
      );
    }
  });
}
