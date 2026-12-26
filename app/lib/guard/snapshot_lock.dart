/// The snapshot's `status.lock` block: the PC lock's rows, as data.
///
/// Built through the lock's own [lockRows], so the phone cannot drift from it.
/// Display-only: nothing that decides, charges or credits may import this.
library;

import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/delayed_view.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/status.dart';
import 'package:leetcode_guard/guard/status_model.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/unit_view.dart';
import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/guard/view_rows.dart';
import 'package:leetcode_guard/guard/view_wire.dart';

/// Cards due in the SOLVE unit at [now], asked the way the lock asks: null off
/// SOLVE, and due cards with no tutor launcher are "cannot check".
DueRead? readReview(
  UnitView view, {
  required GuardFiles files,
  required HmacKey? key,
  required DateTime now,
  Which which = findProgram,
  Map<String, String>? environment,
}) {
  final targets = view.reviewTargets;
  if (targets.isEmpty) return null;
  final rows = TutorFiles(
    files.tutor,
    key,
  ).signedRows(reviewDueFile, strict: true, log: (_) {});
  final answer = rows == null
      ? const DueRead(DueStatus.unknown)
      : decideDue(rows, targets, now.millisecondsSinceEpoch);
  if (answer.status == DueStatus.due &&
      findTutor(files, which: which, environment: environment) == null) {
    return const DueRead(DueStatus.unknown);
  }
  return answer;
}

/// The block for [source]: the lock's screen and rows, in its order.
///
/// `unpaid` is "today still needs credits": a day the balance already covers
/// and a free, sick or not-started day are not unpaid.
Map<String, Object?> lockBlock(
  Verdict verdict,
  ViewSource source, {
  GateDecision? decision,
}) {
  final (:screen, :lines, dropped: _) = lockRows(source);
  final titles = {
    for (final problem in source.pool.problems) problem.slug: problem.title,
  };
  return {
    'unpaid': verdict.needed > 0 && !verdict.chargedToday,
    'unit': screen.unit,
    'phase': screen.phase.name,
    'learn_route': screen.card?.route,
    // The window's own screen, for the phone to draw as it is.
    if (decision != null)
      'view': viewToJson(
        buildViewModel(
          decision,
          source,
          const SolveProbe.unknown(''),
          checkedAt: DateTime(0),
        ),
      ),
    'rows': [
      if (screen.review case final review?)
        {'kind': 'review', 'count': review.count, 'route': review.route}
      else
        for (final line in lines)
          {
            'kind': 'problem',
            'title': titles[line.slug],
            'difficulty': line.difficulty,
            'url': line.url,
            'delayed_check': line.delayed,
          },
    ],
  };
}

/// Reads the pool and the due cards, then builds the block. Writes nothing.
///
/// Solved slugs come from the ledger only, and the pool is the cached ranking:
/// the snapshot has no probe and never fetches.
Future<Map<String, Object?>> gatherLock(
  Verdict verdict,
  UnitView view,
  Ledger ledger, {
  required GuardFiles files,
  required OrderPaths paths,
  required HmacKey? key,
  required DateTime now,
  Which which = findProgram,
  Map<String, String>? environment,
  GateDecision? decision,
}) async {
  final (pool, auth) = await readPool(
    ledger,
    files: files,
    paths: paths,
    key: key,
    now: now,
  );
  return lockBlock(
    decision: decision,
    verdict,
    ViewSource(
      pool: pool,
      auth: auth,
      // Every unsolved problem: the lock's surface scrolls.
      limit: pool.problems.length,
      solvedSlugs: viewSolved(ledger.solvedSlugs, pool.delayed, [
        for (final MapEntry(key: slug, value: credits) in ledgerCredits(
          ledger,
        ).entries)
          for (final credit in credits) (slug, credit.at),
      ]),
      phase: view,
      review: readReview(
        view,
        files: files,
        key: key,
        now: now,
        which: which,
        environment: environment,
      ),
    ),
  );
}
