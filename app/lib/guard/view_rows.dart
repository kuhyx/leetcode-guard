/// The suggestion rows of the lock as data (`_viewmodel_source.py`) and the
/// loop that formats a pool into them (`_viewmodel_lines.py`).
library;

import 'dart:math';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/unit_view.dart';

/// What the suggestion list is drawn from.
class ViewSource {
  /// The [pool], who may filter it, and how many of its rows to show.
  const new({
    required this.pool,
    required this.auth,
    required this.limit,
    this.solvedSlugs = const {},
    this.phase,
    this.review,
  });

  /// The resolved suggestion list.
  final PoolResolution pool;

  /// Whether solved problems could be left out.
  final SignIn auth;

  /// How many problems to list.
  final int limit;

  /// Everything now known to be solved; read again for every repaint.
  final Set<String> solvedSlugs;

  /// The current unit; null shows the whole list.
  final UnitView? phase;

  /// The tutor's due cards in the unit's problems phase.
  final DueRead? review;
}

/// One suggested problem, ready to show.
class ProblemLine {
  /// A row; [url] is a tutor route for the review row.
  const new({
    required this.label,
    required this.url,
    this.slug = '',
    this.mark = '',
    this.difficulty = '',
    this.delayed = false,
  });

  /// The row number and the problem's title.
  final String label;

  /// What Open opens.
  final String url;

  /// Which problem this is.
  final String slug;

  /// The credit it is worth and the acceptance rate.
  final String mark;

  /// `Easy`, `Medium` or `Hard`: picks the colour, never shown.
  final String difficulty;

  /// Whether it is a delayed check.
  final bool delayed;
}

/// The units whose "no Easy left" is already in the log; a repaint runs every
/// second.
final easyWarned = <String>{};

/// [unit]'s problems in pool order; without a unit the pool's own list, the
/// same object. [easyOnly] keeps the free Easy ones, which finish a unit.
List<Problem> unitProblems(
  PoolResolution pool,
  String unit, {
  bool easyOnly = false,
}) {
  final blocks = pool.blocks;
  // Python's empty tuple is one object, so an empty pool stays "the pool".
  if (unit.isEmpty || blocks == null || pool.problems.isEmpty) {
    return pool.problems;
  }
  final delayed = pool.delayedSlugs;
  final mine = [
    for (final problem in pool.problems)
      if (blocks.unitId(problem.topics) == unit &&
          (!easyOnly || (problem.difficulty == 'Easy' && !problem.paidOnly)))
        problem,
  ];
  // An offered delayed check of another unit stays in the rows first shown.
  final wanted = delayed.difference({for (final p in mine) p.slug});
  final extra = [
    for (final problem in pool.problems)
      if (wanted.contains(problem.slug)) problem,
  ];
  final at = min(max(suggestionCount - extra.length, 0), mine.length);
  return [...mine.take(at), ...extra, ...mine.skip(at)];
}

/// Logs once per unit that it had no Easy row; a refill arms it again.
void noteEasyFallback(String unit, {required bool empty}) {
  if (!empty) {
    easyWarned.remove(unit);
  } else if (easyWarned.add(unit)) {
    guardLog(
      '$unit is in SOLVE but has no unsolved free Easy row: '
      "showing the unit's other problems",
    );
  }
}

/// Rows, and the titles of the problems a solve removed from them.
typedef Rows = ({List<ProblemLine> lines, List<String> dropped});

/// One row per unsolved problem of [problems], up to [limit]. A [narrowed]
/// list has no pencil: the unit's card already says it once.
Rows formatLines(
  List<Problem> problems,
  PoolResolution pool,
  int limit,
  Set<String> solvedSlugs, {
  required bool narrowed,
}) {
  final lines = <ProblemLine>[];
  final dropped = <String>[];
  final blocks = narrowed ? null : pool.blocks;
  final delayed = pool.delayedSlugs;
  for (final problem in problems) {
    if (lines.length == limit) break;
    if (solvedSlugs.contains(problem.slug)) {
      dropped.add(problem.title);
      continue;
    }
    final check = delayed.contains(problem.slug);
    lines.add(
      ProblemLine(
        label: '${lines.length + 1}  ${problem.title}',
        url: 'https://leetcode.com/problems/${problem.slug}/',
        slug: problem.slug,
        mark: problemMark(
          problem.difficulty,
          problem.acceptance,
          waits: blocks?.theoryOf(problem.topics).waits ?? false,
          delayed: check,
        ),
        difficulty: problem.difficulty,
        delayed: check,
      ),
    );
  }
  return (lines: lines, dropped: dropped);
}
