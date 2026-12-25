/// The harvest's delayed-checks step (`_delayed_sync.py`): the only writer of
/// the record of offers and solves. Credits and the lock never read it.
library;

import 'package:leetcode_guard/guard/delayed_plan.dart';
import 'package:leetcode_guard/guard/delayed_seen.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Records this run's offers and solves, and describes it for the journal.
///
/// Throws a `FileSystemException` when the record cannot be written.
Future<String> delayedLine({
  required String ledgerPath,
  required HmacKey? key,
  required DelayedPaths paths,
  required DateTime now,
  LockTiming timing = const LockTiming(),
}) async {
  final ledger = Ledger.load(ledgerPath, key);
  final plan = readPlan(
    ledger,
    ledger.solvedSlugs,
    now: epochSeconds(now),
    paths: paths,
  );
  final wrote = await lockedSeen(
    paths.seen,
    () async => _record(plan, paths.seen),
    timing: timing,
  );
  final line =
      '${plan.offers.length} offered, ${plan.solves.length} solved, '
      '${plan.held.length} held';
  return wrote == null || wrote == 0 ? line : '$line (recorded $wrote)';
}

int _record(DelayedPlan plan, String path) {
  final seen = readSeen(path);
  var wrote = 0;
  for (final offer in plan.unrecorded) {
    if (seen.containsKey(offer.slug)) continue;
    seen[offer.slug] = Seen(
      kind: offer.kind,
      unit: offer.unit,
      offeredAt: offer.offeredAt,
    );
    wrote++;
  }
  for (final solve in plan.solves) {
    if (seen[solve.slug]?.solvedAt != null) continue;
    seen[solve.slug] = Seen(
      kind: solve.kind,
      unit: solve.unit,
      offeredAt: solve.offeredAt,
      submissionId: solve.submissionId,
      solvedAt: solve.solvedAt,
    );
    wrote++;
  }
  if (wrote > 0) writeSeen(seen, path);
  return wrote;
}
