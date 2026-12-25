/// Turns accepted answers into credits, and seeds the first run
/// (`_harvest.py`).
///
/// A credit is keyed on LeetCode's submission id, so asking again adds nothing
/// and there is no cap and no time window. The first run would find weeks of
/// old work, so it notes those ids as worth nothing instead. It charges
/// nothing: a charge is what unlocks a day, and deleting the ledger must not
/// give one away.
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';

/// What one look at LeetCode's list found.
class HarvestResult {
  /// [newCredits] are not yet in the ledger.
  const new({
    required this.newCredits,
    required this.alreadyKnown,
    required this.usable,
    required this.reason,
  });

  /// The credits to add.
  final List<LedgerEntry> newCredits;

  /// How many answers had their credit before.
  final int alreadyKnown;

  /// False when LeetCode could not be asked: not the same as nothing new.
  final bool usable;

  /// A sentence about it.
  final String reason;

  /// How many credits were found.
  int get gained => newCredits.length;
}

/// Whether [ledger] has never been seeded.
bool needsSeeding(Ledger ledger) => ledger.ofKind(Kind.bootstrap).isEmpty;

/// Notes what [probe] lists as solved before the gate, and saves to [path].
///
/// Gives how many, or null when LeetCode could not be asked: a bootstrap row
/// covering nothing would let the next run mint the whole list as credits.
int? seedLedger(
  Ledger ledger,
  SolveProbe probe, {
  required Day day,
  required EntryMaker make,
  required String path,
}) {
  if (!probe.usable) {
    guardLog(
      'declining to seed the ledger from an unverifiable probe '
      '(${probe.reason}) -- will retry',
    );
    return null;
  }
  final count = probe.submissions.length;
  ledger
    ..append([
      for (final solve in probe.submissions) make.seen(solve, day),
      make.bootstrap(day, seeded: count),
    ])
    ..save(path);
  guardLog(
    'seeded a new ledger with $count pre-existing submissions -- they are '
    'recorded as already-seen and grant no credit. This run does not arm '
    '(see cmd_lock); the next one gates normally.',
  );
  return count;
}

/// The credits [probe] holds that [ledger] has not; [ledger] stays as it is.
HarvestResult harvest(
  Ledger ledger,
  SolveProbe probe, {
  required Day day,
  required EntryMaker make,
}) {
  if (!probe.usable) {
    return HarvestResult(
      newCredits: const [],
      alreadyKnown: 0,
      usable: false,
      reason: probe.reason,
    );
  }
  final fresh = [
    for (final solve in probe.submissions)
      if (!ledger.has('ac:${solve.id}')) make.credit(solve, day),
  ];
  final known = probe.submissions.length - fresh.length;
  return HarvestResult(
    newCredits: fresh,
    alreadyKnown: known,
    usable: true,
    reason: '${fresh.length} new, $known already credited',
  );
}

/// Adds the found credits and saves to [path]; whether it was written.
bool commitHarvest(Ledger ledger, HarvestResult result, String path) {
  if (result.newCredits.isEmpty) return false;
  ledger.append(result.newCredits);
  return ledger.save(path);
}
