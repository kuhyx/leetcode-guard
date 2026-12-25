/// What-if: a goal, a date, and the base price that connects them
/// (`_scenario.py`).
///
/// The same pay-it-all reading of the debt as the projection, so the numbers
/// agree with the lines printed above them. A goal is absolute ("Easy reaches
/// 837"), and one required credit is one new problem.
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/projection.dart';

/// A base price below one is a free day by another name.
const minPrice = 1;

/// How far past the last gated day the landing search looks: every gated day
/// costs a credit, so only a nearly all free calendar runs past it.
const landingHorizonDays = 3650;

/// Absolute solved-count targets, for the difficulties that were set.
class Goal {
  /// The targets in [counts], by LeetCode's word for the difficulty.
  const new(this.counts);

  /// The wanted number of solved problems per difficulty.
  final Map<String, int> counts;

  /// Credits the goal still requires: each shortfall at its weight.
  int needed(Progress progress) {
    var sum = 0;
    for (final MapEntry(key: name, value: count) in counts.entries) {
      final short = count - progress.solved[name]!;
      if (short > 0) sum += short * difficultyWeights[name]!;
    }
    return sum;
  }

  /// Difficulties whose target exceeds what exists on the site.
  List<String> unreachable(Progress progress) => [
    for (final name in difficulties)
      if ((counts[name] ?? 0) > progress.total[name]!) name,
  ];

  /// Whether a Medium or Hard target was set: they wait on Easy.
  bool get beyondEasy => difficulties.skip(1).any(counts.containsKey);
}

/// A price as an exact fraction of credits.
typedef Price = ({int numerator, int denominator});

/// The what-if, worked.
class Scenario {
  /// The figures of one what-if.
  const new({
    required this.target,
    required this.baseCost,
    required this.needed,
    required this.forced,
    required this.landsOn,
    required this.exactPrice,
    required this.minimalPrice,
    required this.minimalLandsOn,
  });

  /// The date the what-if was worked for.
  final Day target;

  /// The price the user typed.
  final int baseCost;

  /// Credits the goal requires from where the counts stand.
  final int needed;

  /// What [baseCost] collects by the target.
  final int forced;

  /// The first day [baseCost] collects [needed]; null past the horizon.
  final Day? landsOn;

  /// The base price that lands the goal on the target exactly; null when no
  /// priced day lies in range.
  final Price? exactPrice;

  /// The smallest whole price at or above [exactPrice], at least [minPrice].
  final int? minimalPrice;

  /// Where [minimalPrice] lands the goal.
  final Day? minimalLandsOn;

  /// Credits the typed price leaves unearned on the target date.
  int get shortfall => needed > forced ? needed - forced : 0;
}

/// The first day on which the demanded credits reach [needed]: the sum of the
/// projection, one day at a time, past its target if need be.
Day? landingDay(
  Projection projection,
  int needed, {
  required bool Function(Day day) isFree,
  required int Function(Day day) costOf,
}) {
  var collected = projection.debt - projection.available;
  var cursor = projection.firstDay;
  if (collected >= needed) return cursor;
  final horizon = cursor.plus(needed + landingHorizonDays);
  while (!(horizon < cursor)) {
    if (!isFree(cursor)) {
      collected += costOf(cursor);
      if (collected >= needed) return cursor;
    }
    cursor = cursor.plus(1);
  }
  return null;
}

/// The base price at which the gated days up to the target sum to [needed];
/// null when no day in range scales with the price. Days before
/// [repriceDate] keep their price.
Price? exactPrice(
  Projection projection,
  int needed, {
  required bool Function(Day day) isFree,
}) {
  var fixed = 0;
  var units = 0;
  var cursor = projection.firstDay;
  while (!(projection.target < cursor)) {
    if (!isFree(cursor)) {
      if (cursor < repriceDate) {
        fixed += dayCost(cursor);
      } else {
        final (:perBase, :flat) = baseTerms(cursor);
        units += perBase;
        fixed += flat;
      }
    }
    cursor = cursor.plus(1);
  }
  if (units == 0) return null;
  final remaining = needed - projection.debt + projection.available - fixed;
  return (numerator: remaining > 0 ? remaining : 0, denominator: units);
}

/// Works the what-if; [projection] is the one already made at [baseCost].
Scenario buildScenario(
  int baseCost,
  Goal goal,
  Progress progress,
  Projection projection, {
  required bool Function(Day day) isFree,
}) {
  final needed = goal.needed(progress);
  final exact = exactPrice(projection, needed, isFree: isFree);
  int? minimal;
  if (exact != null) {
    final (:numerator, :denominator) = exact;
    final ceiling = (numerator + denominator - 1) ~/ denominator;
    minimal = ceiling > minPrice ? ceiling : minPrice;
  }
  Day? lands(int price) => landingDay(
    projection,
    needed,
    isFree: isFree,
    costOf: (day) => dayCost(day, base: price),
  );
  return Scenario(
    target: projection.target,
    baseCost: baseCost,
    needed: needed,
    forced: projection.required,
    landsOn: lands(baseCost),
    exactPrice: exact,
    minimalPrice: minimal,
    minimalLandsOn: minimal == null ? null : lands(minimal),
  );
}
