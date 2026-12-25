/// The what-if as lines of text, for the CLI and the status window
/// (`_scenario_text.py`).
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/projection.dart';
import 'package:leetcode_guard/guard/scenario.dart';

/// Said under a goal with Medium or Hard in it.
const beyondEasyNote =
    "The goal sums each difficulty's shortfall in credits (Easy 1, Medium 2, "
    'Hard 4 per solve) -- it is yours to pick which. The rows above fill Easy '
    'first, so they show Medium and Hard moving only once Easy is exhausted.';

/// Said when the price changes nothing before the target.
const noPricedDay =
    'No priced day lies between now and that date, so no price can land the '
    'goal.';

/// What each weekday costs at the Tue-Thu price [baseCost].
String pricesLine(int baseCost) =>
    'Prices: ${Pricing.tiered(baseCost).describe()}.';

/// The goal and how far off each of its counts is.
String goalLine(Goal goal, Progress progress) {
  final parts = [
    for (final name in difficulties)
      if (goal.counts[name] case final count?)
        '$name $count (${_more(count - progress.solved[name]!)} more)',
  ];
  return 'Goal: ${parts.join(', ')}.';
}

int _more(int difference) => difference > 0 ? difference : 0;

String _when(Day? day) =>
    day == null ? 'never within the horizon' : 'on ${formatTarget(day)}';

// Two decimals as Python writes them. A double is an exact tie only when it is
// an odd number of eighths, and Python takes those to the even side.
String _twoDecimals(double value) {
  if (value * 8 % 2 != 1) return value.toStringAsFixed(2);
  return (double.parse(roundedEven(value * 100)) / 100).toStringAsFixed(2);
}

String _typedPriceLine(Scenario scenario) {
  if (scenario.needed == 0) return 'The goal is already reached.';
  final start =
      'At price ${scenario.baseCost}: ${scenario.forced} forced by '
      '${formatTarget(scenario.target)}, ';
  if (scenario.shortfall == 0) {
    return '${start}the goal needs ${scenario.needed} credits -- reached '
        '${_when(scenario.landsOn)}.';
  }
  return '$start${scenario.shortfall} short of the ${scenario.needed} credits '
      'the goal needs -- reached ${_when(scenario.landsOn)}.';
}

String _minimalPriceLine(Scenario scenario) {
  final price = scenario.exactPrice;
  if (price == null) return noPricedDay;
  final exact = _twoDecimals(price.numerator / price.denominator);
  return 'Price that lands the goal exactly on '
      '${formatTarget(scenario.target)}: $exact; smallest whole price '
      '${scenario.minimalPrice}, which lands it '
      '${_when(scenario.minimalLandsOn)}.';
}

/// The goal, what the typed price does to it, and the price that makes it.
List<String> scenarioLines(Scenario scenario, Goal goal, Progress progress) {
  final line = goalLine(goal, progress);
  String over(String name) =>
      '$name ${goal.counts[name]} exceeds the ${progress.total[name]} on the '
      'site.';
  final beyond = goal.unreachable(progress).map(over);
  if (beyond.isNotEmpty) return [line, ...beyond];
  return [
    line,
    _typedPriceLine(scenario),
    if (scenario.needed != 0) _minimalPriceLine(scenario),
    if (goal.beyondEasy) beyondEasyNote,
  ];
}
