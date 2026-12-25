/// "Done N of M" for a day the gate still holds (`_gate_progress.py`,
/// `_earned_today.py`).
///
/// The guard signs the fact because only it knows the price; earned_time pays
/// the shutdown bonus in proportion. The row is kind `progress`, which no
/// balance, debt or clock reads, so it decides nothing.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/balance.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Trusted credits whose row is dated [day], in the balance's unit.
///
/// By the row's day and not its id: a finish credit has no day in its id.
int earnedToday(
  Ledger ledger, {
  required Day day,
  Map<String, String>? levels,
}) => ledger
    .ofKind(Kind.credit)
    .where((entry) => entry.day == day.key && ledger.trusts(entry))
    .fold(0, (sum, entry) => sum + creditValue(entry, levels));

/// What the day of [decision] has done, and of how much.
///
/// Done is the most of what was earned today, what the gate counts as
/// available (work done ahead) and zero, so a negative carried balance never
/// shrinks today's own earnings.
({int done, int target}) progressCounts(
  Ledger ledger,
  GateDecision decision, {
  Map<String, String>? levels,
}) {
  final earned = earnedToday(ledger, day: decision.day, levels: levels);
  final done = max(max(earned, decision.balance.available), 0);
  return (done: done, target: done + decision.needed);
}

Map<String, String> _levels(GuardFiles files, HmacKey? key) =>
    trustedLevels(Ledger.load(files.difficulty, key));

/// Signs "done of target" into [ledger] and to [path] for a day that is gated,
/// uncharged and still short, with at least one credit done. Never throws.
///
/// An unsigned row is not written: earned_time ignores it, and as the ledger
/// only grows, its id would block the signed one for good. Says whether a row
/// was written.
bool applyProgress(
  Ledger ledger,
  GateDecision decision,
  String path, {
  required DateTime now,
  required GuardFiles files,
  required HmacKey? key,
}) {
  try {
    if (decision.state != GateState.insufficient) return false;
    final (:done, :target) = progressCounts(
      ledger,
      decision,
      levels: _levels(files, key),
    );
    final id = 'progress:${decision.day.key}:$done:$target';
    if (done < 1 || ledger.has(id)) return false;
    final row = EntryMaker(
      now: now,
      key: key,
    ).progress(decision.day, done: done, target: target);
    if (row.signature == null) {
      guardLog('progress row not signed (HMAC key unreadable): skipped');
      return false;
    }
    ledger.append([row]);
    return ledger.save(path);
  } on Exception catch (error) {
    guardLog('progress row not written: $error');
    return false;
  }
}

/// The dots of the study strip: one hollow per credit still owed, one filled
/// per credit done. For display only; nothing that decides may use it.
///
/// Hollow is at least 1. Filled is null when it cannot be read, never 0.
/// Never throws.
({int hollow, int? filled}) stripCounts(
  Ledger ledger,
  GateDecision decision, {
  required GuardFiles files,
  required HmacKey? key,
}) {
  try {
    final (:done, :target) = progressCounts(
      ledger,
      decision,
      levels: _levels(files, key),
    );
    return (hollow: max(1, target - done), filled: done);
  } on Exception catch (error) {
    guardLog('progress count failed: $error');
    return (hollow: max(1, decision.needed), filled: null);
  }
}
