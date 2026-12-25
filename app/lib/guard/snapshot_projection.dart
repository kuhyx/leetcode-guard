/// The projection for every date the app offers (`_snapshot_projection.py`).
///
/// The app never projects: the prices, the off days and the debt are rules of
/// this side, so it only picks one of these dates.
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/off_days.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/projection.dart';
import 'package:leetcode_guard/guard/status_model.dart';
import 'package:leetcode_guard/guard/status_projection.dart';

const _daily = 90;
const _monthEnds = 12;

/// Today and the 89 days after it, and the last day of this month and of the
/// 11 after it: ascending, no repeats.
List<Day> projectionTargets(Day today) {
  final [year, month, _] = [
    for (final part in today.key.split('-')) int.parse(part),
  ];
  final days = {
    for (var i = 0; i < _daily; i++) today.plus(i).key,
    // Day 0 of a month is the last day of the one before.
    for (var i = 1; i <= _monthEnds; i++) Day(year, month + i, 0).key,
  };
  return [for (final key in days.toList()..sort()) ?Day.parse(key)];
}

/// [projection] as plain data; `projected` is null when the counts are unknown.
Map<String, Object?> projectionMap(Projection projection) => {
  'target': projection.target.key,
  'first_day': projection.firstDay.key,
  'gated_days': projection.gatedDays,
  'free_days': projection.freeDays,
  'sick_days': projection.sickDays,
  'base_cost': projection.baseCost,
  'debt': projection.debt,
  'available': projection.available,
  'required': projection.required,
  'rules_demand': projection.rulesDemand,
  'debt_left_by_rules': projection.debtLeftByRules,
  'projected': projection.projected,
};

/// Every target's projection, under its date.
Map<String, Object?> buildProjections(
  StatusSnapshot snapshot,
  Progress? progress, {
  required OffDays off,
  required DateTime now,
}) {
  final position = positionOf(snapshot, off: off, now: now);
  return {
    for (final target in projectionTargets(position.today))
      target.key: projectionMap(
        project(target, position, isFree: off.isFree, progress: progress),
      ),
  };
}
