/// The order of the suggestion list (`rank_pool` of `_problem.py`), and the
/// delayed checks applied to it (`_pool_delayed.py`).
///
/// Held twins leave before the live check, so the rows below fill its top.
/// Re-queued checks come back after it, being solved already, and only once no
/// free Easy is left: a repeat waits behind every new Easy.
library;

import 'package:leetcode_guard/guard/delayed_plan.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/unit_rank.dart';

const _difficultyOrder = {'Easy': 0, 'Medium': 1, 'Hard': 2};
const _unknownRank = 3;

// Difficulty, then the block key (zeros without one).
(int, int, int, int) _place(Problem problem, RankKey? key) {
  final (first, second, third) = key?.call(problem) ?? (0, 0, 0);
  final difficulty = _difficultyOrder[problem.difficulty] ?? _unknownRank;
  return (difficulty, first, second, third);
}

int _compare((int, int, int, int) one, (int, int, int, int) other) {
  var order = one.$1.compareTo(other.$1);
  if (order == 0) order = one.$2.compareTo(other.$2);
  if (order == 0) order = one.$3.compareTo(other.$3);
  if (order == 0) order = one.$4.compareTo(other.$4);
  return order;
}

/// The free, unsolved [problems]: easiest first, then by [block], then highest
/// acceptance; equal ones keep their order.
List<Problem> rankPool(
  Iterable<Problem> problems, {
  Set<String> solved = const {},
  RankKey? block,
}) {
  final kept = [
    for (final problem in problems)
      if (!problem.paidOnly &&
          problem.status != 'ac' &&
          !solved.contains(problem.slug))
        problem,
  ];
  final rows =
      [
        for (final (index, problem) in kept.indexed)
          (place: _place(problem, block), index: index, problem: problem),
      ]..sort((one, other) {
        var order = _compare(one.place, other.place);
        if (order != 0) return order;
        final high = one.problem.acceptance;
        final low = other.problem.acceptance;
        if (high != low) order = high > low ? -1 : 1;
        return order != 0 ? order : one.index.compareTo(other.index);
      });
  return [for (final row in rows) row.problem];
}

/// [ranked] without the twins still held back.
List<Problem> withoutHeld(List<Problem> ranked, DelayedPlan plan) =>
    plan.held.isEmpty
    ? ranked
    : [
        for (final problem in ranked)
          if (!plan.held.contains(problem.slug)) problem,
      ];

/// Whether a free Easy is still on the list.
bool easyLeft(Iterable<Problem> ranked) =>
    ranked.any((problem) => problem.difficulty == 'Easy' && !problem.paidOnly);

/// [ranked] with the re-queued checks of [pool] put back, each right behind
/// its unit by [key], and the offers the list now shows.
(List<Problem>, List<(String, double)>) withRequeued(
  List<Problem> ranked,
  Iterable<Problem> pool,
  DelayedPlan plan,
  RankKey? key,
) {
  final present = {for (final problem in ranked) problem.slug};
  final back = easyLeft(ranked)
      ? <String>{}
      : plan.requeued.toSet().difference(present);
  final result = [...ranked];
  if (back.isNotEmpty) {
    for (final problem in pool) {
      if (back.contains(problem.slug) && !problem.paidOnly) {
        result.insert(_afterUnit(result, problem, key), problem);
        back.remove(problem.slug);
      }
    }
  }
  final shown = {for (final problem in result) problem.slug};
  return (
    result,
    [
      for (final pair in plan.delayed)
        if (shown.contains(pair.$1)) pair,
    ],
  );
}

// A unit with nothing left puts its check where the unit would be.
int _afterUnit(List<Problem> ranked, Problem problem, RankKey? key) {
  if (key == null) return ranked.length;
  final mine = _place(problem, key);
  return ranked.lastIndexWhere((row) => _compare(_place(row, key), mine) <= 0) +
      1;
}
