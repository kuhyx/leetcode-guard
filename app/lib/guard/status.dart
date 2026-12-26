/// Read-only view of the gate's state: the ledger and the pool
/// cache answer everything, so nothing here can start a network fetch.
library;

import 'package:leetcode_guard/guard/clock_guard.dart';
import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/gate_today.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/status_model.dart';
import 'package:leetcode_guard/guard/status_text.dart';
import 'package:leetcode_guard/guard/status_unit.dart';

/// The cached pool, minus the ledger's solves, and the sign-in.
Future<(PoolResolution, SignIn)> readPool(
  Ledger ledger, {
  required GuardFiles files,
  required OrderPaths paths,
  required HmacKey? key,
  required DateTime now,
}) async {
  final auth = SignIn.load(files.config('cookies.json'));
  // Without a `post` the resolver cannot fetch.
  final pool = await resolvePool(
    null,
    files.pool,
    now: now,
    solved: SolvedKnowledge(
      auth: auth,
      slugs: ledger.solvedSlugs,
      key: key,
      ledger: ledger,
    ),
    paths: paths,
  );
  return (pool, auth);
}

/// Puts the snapshot together. Reads only.
Future<StatusSnapshot> gatherStatus({
  required GuardFiles files,
  required OrderPaths paths,
  required HmacKey? key,
  required DateTime now,
  int limit = suggestionCount,
}) async {
  final day = Day.local(now);
  final ledger = Ledger.load(files.ledger, key);
  final decision = decideToday(
    ledger,
    day: day,
    now: now,
    key: key,
    files: files,
  );
  final extra = decision.debt.surchargeOn(decision.day);
  final balance = decision.balance;
  final clockTrusted = clockFault(ledger, day) == null;
  final (pool, auth) = await readPool(
    ledger,
    files: files,
    paths: paths,
    key: key,
    now: now,
  );
  final blocks = pool.blocks;
  final delayed = pool.delayedSlugs;
  return StatusSnapshot(
    decision: decision,
    day: day.key,
    weekday: day.weekdayName,
    cost: decision.cost,
    debt: decision.debt,
    surcharge: extra < decision.cost ? extra : decision.cost,
    clockTrusted: clockTrusted,
    verdict: verdictOf(decision),
    balance: BalanceView(
      credits: balance.credits,
      charged: balance.charged,
      available: balance.available,
      integrityOk: balance.integrityOk,
      tampered: ledger.tampered,
      discounted: balance.discounted,
      unparsable: ledger.unparsable,
      solves: {...balance.solves},
    ),
    pool: PoolView(
      authPresent: auth.cookies != null,
      authNote: auth.note,
      source: pool.source.label,
      notes: pool.notes,
      suggestions: [
        for (final problem in pool.window(limit))
          Suggestion(
            title: problem.title,
            difficulty: problem.difficulty,
            acRate: problem.acceptance,
            url: 'https://leetcode.com/problems/${problem.slug}/',
            unit: blocks?.unitId(problem.topics) ?? '',
            theory: blocks?.theoryOf(problem.topics).name ?? '',
            delayedCheck: delayed.contains(problem.slug),
          ),
      ],
    ),
    unit: gatherUnit(
      ledger,
      files: files,
      key: key,
      curriculum: Curriculum.load(paths.delayed.curriculum),
      day: day,
    ),
  );
}

/// The snapshot's record of [decision].
Verdict verdictOf(GateDecision decision) => Verdict(
  state: decision.state.label,
  locked: decision.state.locked,
  reason: decision.reason,
  needed: decision.needed,
  chargedToday: decision.state == GateState.alreadyCharged,
);

/// `--status`: prints the snapshot through [out]; the exit code is 1 when the
/// gate is locked, else 0.
Future<int> runStatus({
  required GuardFiles files,
  required OrderPaths paths,
  required HmacKey? key,
  required DateTime now,
  required void Function(String text) out,
}) async {
  final snapshot = await gatherStatus(
    files: files,
    paths: paths,
    key: key,
    now: now,
  );
  out(formatStatus(snapshot));
  return snapshot.verdict.locked ? 1 : 0;
}
