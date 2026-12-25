/// Checks the rows the user scrolls to against LeetCode, a batch at a time
/// (`_lock_reveal.py`).
///
/// Only the top of the pool was confirmed before the window opened: a request
/// per problem would trip the rate limit. A solve found here leaves the pool
/// instead of joining the solves the status line names, as it did not land
/// during this lock.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/live_solved.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_phase.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/view_rows.dart';

/// Owns how many rows were shown, which were checked, and the one batch.
class Reveal {
  /// The pool resolution already confirmed the first [suggestionCount]. [rows]
  /// are what the window shows; [onSolved] runs when some left the pool.
  new(this.deps, this.run, {required this.rows, required this.onSolved})
    : _checked = {
        for (final problem in deps.pool.problems.take(suggestionCount))
          problem.slug,
      };

  /// What the lock is given.
  final LockDeps deps;

  /// This run; nothing is asked once it is closed.
  final RunState run;

  /// The rows of the model shown now.
  final List<ProblemLine> Function() rows;

  /// Builds the model again and paints it.
  final void Function() onSolved;

  final Set<String> _checked;
  int _depth = 0;
  bool _asking = false;

  /// Whether a check learned nothing: the next would be just as blind.
  bool blind = false;

  /// The window now has [depth] rows: makes sure they get checked.
  void show(int depth) {
    if (depth > _depth) _depth = depth;
    if (run.closed || blind || _asking) return;
    // A delayed check on offer is solved on purpose: "solved" on LeetCode must
    // not take it away.
    final offered = deps.pool.delayedSlugs;
    final slugs = [
      for (final row in rows().take(_depth))
        if (row.slug.isNotEmpty &&
            !_checked.contains(row.slug) &&
            !offered.contains(row.slug))
          row.slug,
    ].take(rowBatch).toList();
    if (slugs.isEmpty) return;
    _asking = true;
    unawaited(_ask(slugs));
  }

  Future<void> _ask(List<String> slugs) async {
    final LiveSolved found;
    try {
      found = await checkSolved(deps.post, slugs);
    } on Object catch (error, trace) {
      guardLog(
        'the scrolled-row solved-check raised; stopping it: $error\n$trace',
      );
      blind = true;
      return;
    } finally {
      _asking = false;
    }
    if (run.closed) return;
    _checked.addAll(slugs);
    if (!found.signedIn) {
      blind = true;
      return;
    }
    if (found.solved.isNotEmpty) {
      _drop(found.solved);
      onSolved();
    }
    show(0);
  }

  void _drop(Set<String> solved) {
    final pool = deps.pool;
    final kept = pool.delayedSlugs;
    deps.pool = PoolResolution(
      problems: [
        for (final problem in pool.problems)
          if (!solved.contains(problem.slug) || kept.contains(problem.slug))
            problem,
      ],
      source: pool.source,
      notes: pool.notes,
      blocks: pool.blocks,
      delayed: pool.delayed,
    );
  }
}
