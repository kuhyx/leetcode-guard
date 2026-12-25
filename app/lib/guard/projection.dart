/// How many problems will be solved by a date, if the gate stays fed
/// (`_projection.py`).
///
/// The sum is every gated day's base price, plus the whole debt, minus what is
/// banked. The surcharge is not added: it is the debt being repaid, and adding
/// both would count the debt twice.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/progress.dart';

/// The goal date set on 2026-11-21; `--by` still overrides it.
final goalDate = Day(2027, 7, 31);

/// Reads `dd.mm.yyyy` or an ISO date; null when [text] is no date.
Day? parseTarget(String text) {
  var cleaned = text.trim();
  final dotted = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(cleaned);
  if (dotted != null) {
    String two(int group) {
      final digits = dotted[group]!.replaceFirst(RegExp(r'^0+(?=\d)'), '');
      return digits.padLeft(2, '0');
    }

    cleaned = '${dotted[3]}-${two(2)}-${two(1)}';
  }
  final day = _fromIso(cleaned);
  if (day == null) guardLog("ignoring an unparsable target date '$text'");
  return day;
}

// The forms Python's `date.fromisoformat` takes: calendar and ISO week dates.
Day? _fromIso(String text) {
  // Python has no year 0.
  if (text.startsWith('0000')) return null;
  final basic = RegExp(r'^(\d{4})(\d\d)(\d\d)$').firstMatch(text);
  if (basic != null) return Day.parse('${basic[1]}-${basic[2]}-${basic[3]}');
  final week = RegExp(r'^(\d{4})(-?)W(\d\d)(?:\2([1-7]))?$').firstMatch(text);
  if (week == null) return Day.parse(text);
  final year = int.parse(week[1]!);
  // Week 1 is the week of 4 January.
  Day firstMonday(int of) {
    final fourth = Day(of, 1, 4);
    return fourth.plus(-fourth.weekday);
  }

  final number = int.parse(week[3]!);
  final monday = firstMonday(year).plus(7 * (number - 1));
  if (number < 1 || !(monday < firstMonday(year + 1))) return null;
  return monday.plus(int.parse(week[4] ?? '1') - 1);
}

/// [goalDate], or the end of [today]'s year once it has passed, so that the
/// projection never starts on a past date.
Day defaultTarget(Day today) => goalDate < today
    ? Day(int.parse(today.key.substring(0, 4)), 12, 31)
    : goalDate;

/// `dd.mm.yyyy`, the way the entry takes it back.
String formatTarget(Day day) {
  final [year, month, date] = day.key.split('-');
  return '$date.$month.${int.parse(year)}';
}

/// [solved] as a percentage of [total]; 0 when there is no total.
double percent(int solved, int total) =>
    total <= 0 ? 0 : 100.0 * solved / total;

/// The facts a projection starts from.
class Position {
  /// The position on [today]; [isSick] is the sick-day pool, kept apart from
  /// the free days so that a report can say which was which.
  const new({
    required this.today,
    required this.chargedToday,
    required this.available,
    required this.debtOutstanding,
    this.isSick = _neverSick,
  });

  /// The day the question is asked.
  final Day today;

  /// Whether today is already paid for.
  final bool chargedToday;

  /// Credits banked.
  final int available;

  /// Debt still owed.
  final int debtOutstanding;

  /// Whether a day is marked sick.
  final bool Function(Day) isSick;
}

bool _neverSick(Day day) => false;

/// A projection with its working.
class Projection {
  /// What [project] worked out.
  const new({
    required this.target,
    required this.firstDay,
    required this.gatedDays,
    required this.freeDays,
    required this.baseCost,
    required this.debt,
    required this.available,
    required this.repaidByRules,
    required this.projected,
    this.sickDays = 0,
  });

  /// The date asked about.
  final Day target;

  /// The first day counted: tomorrow when today is settled.
  final Day firstDay;

  /// Days in range that are neither free nor sick.
  final int gatedDays;

  /// Days in range the shared pool marks free.
  final int freeDays;

  /// Days in range marked sick.
  final int sickDays;

  /// The gated days' base prices.
  final int baseCost;

  /// Outstanding debt, counted in full.
  final int debt;

  /// Credits banked.
  final int available;

  /// Debt the rules collect by [target]: at most 1 per surcharged day.
  final int repaidByRules;

  /// Solved per difficulty after [required] new solves; null when the current
  /// counts are unknown.
  final Map<String, int>? projected;

  /// New credits needed when all the debt is paid.
  int get required => max(0, baseCost + debt - available);

  /// What the rules will have collected by [target].
  int get rulesDemand => max(0, baseCost + repaidByRules - available);

  /// Debt still owed on [target] under the rules.
  int get debtLeftByRules => debt - repaidByRules;
}

// Easy first, then Medium, then Hard, as the suggestions are served. A
// leftover credit too small for the next problem buys nothing.
Map<String, int> _fillEasyFirst(Progress progress, int budget) {
  final projected = Map.of(progress.solved);
  var left = budget;
  for (final name in difficulties) {
    final weight = difficultyWeights[name]!;
    final take = min(left ~/ weight, progress.remaining(name));
    projected[name] = projected[name]! + take;
    left -= take * weight;
  }
  return projected;
}

/// The position on [target]. [costOf] is the live price table unless a what-if
/// asks otherwise.
Projection project(
  Day target,
  Position position, {
  required bool Function(Day) isFree,
  required Progress? progress,
  int Function(Day) costOf = dayCost,
}) {
  final firstDay = position.chargedToday
      ? position.today.plus(1)
      : position.today;
  var gated = 0;
  var free = 0;
  var sick = 0;
  var baseCost = 0;
  var surcharged = 0;
  for (var day = firstDay; !(target < day); day = day.plus(1)) {
    if (isFree(day)) {
      free++;
    } else if (position.isSick(day)) {
      sick++;
    } else {
      gated++;
      baseCost += costOf(day);
      if (surchargeApplies(day)) surcharged++;
    }
  }
  final required = max(
    0,
    baseCost + position.debtOutstanding - position.available,
  );
  return Projection(
    target: target,
    firstDay: firstDay,
    gatedDays: gated,
    freeDays: free,
    sickDays: sick,
    baseCost: baseCost,
    debt: position.debtOutstanding,
    available: position.available,
    repaidByRules: min(position.debtOutstanding, surcharged),
    projected: progress == null ? null : _fillEasyFirst(progress, required),
  );
}
