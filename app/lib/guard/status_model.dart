/// The read-only status snapshot's shape, grouped by what
/// each part answers.
library;

import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/status_unit.dart';

/// One suggested problem, flattened for display and for the MCP.
class Suggestion {
  /// One row of the list.
  const new({
    required this.title,
    required this.difficulty,
    required this.acRate,
    required this.url,
    this.unit = '',
    this.theory = '',
    this.delayedCheck = false,
  });

  /// The problem's name.
  final String title;

  /// LeetCode's word for how hard it is.
  final String difficulty;

  /// The share of accepted submissions, in percent.
  final double acRate;

  /// The problem's page.
  final String url;

  /// The curriculum block it is served in; empty without a curriculum.
  final String unit;

  /// `none`, `done`, `pending` or `unknown` for that block's tutor module.
  final String theory;

  /// Offered to see whether a repaired idea holds. Credits are unchanged.
  final bool delayedCheck;
}

/// The gate's answer for today.
class Verdict {
  /// One decision, as words and numbers.
  const new({
    required this.state,
    required this.locked,
    required this.reason,
    required this.needed,
    required this.chargedToday,
  });

  /// The word other programs read.
  final String state;

  /// Whether the PC is locked.
  final bool locked;

  /// Why, as a sentence.
  final String reason;

  /// Solves still missing.
  final int needed;

  /// Whether an earlier run settled today.
  final bool chargedToday;
}

/// The ledger's balance, and how much of the ledger could be trusted.
class BalanceView {
  /// The counts of one ledger.
  const new({
    required this.credits,
    required this.charged,
    required this.available,
    required this.integrityOk,
    required this.tampered,
    required this.discounted,
    required this.unparsable,
    this.solves = const {},
  });

  /// Credits earned.
  final int credits;

  /// Credits spent.
  final int charged;

  /// Credits left.
  final int available;

  /// Whether signatures could be checked.
  final bool integrityOk;

  /// Entries that failed their signature.
  final int tampered;

  /// Credits not counted.
  final int discounted;

  /// Rows that could not be read.
  final int unparsable;

  /// Counted submissions by difficulty, plus `unknown`.
  final Map<String, int> solves;
}

/// Where the suggestions came from, and whether cookies filtered them.
class PoolView {
  /// The list and its story.
  const new({
    required this.authPresent,
    required this.authNote,
    required this.source,
    required this.notes,
    required this.suggestions,
  });

  /// Whether there is a stored session.
  final bool authPresent;

  /// What the session's state means for the list.
  final String authNote;

  /// `live`, `cache`, `stale-cache` or `none`.
  final String source;

  /// What to tell about the list.
  final List<String> notes;

  /// The problems.
  final List<Suggestion> suggestions;
}

/// Everything the gate knows without touching the network.
class StatusSnapshot {
  /// The state of one moment.
  const new({
    required this.day,
    required this.weekday,
    required this.cost,
    required this.debt,
    required this.surcharge,
    required this.clockTrusted,
    required this.verdict,
    required this.balance,
    required this.pool,
    required this.unit,
    this.decision,
  });

  /// What the gate would decide now, for the lock's screen.
  final GateDecision? decision;

  /// Today as `YYYY-MM-DD`.
  final String day;

  /// Today's name.
  final String weekday;

  /// Today's full price: the day plus any debt surcharge.
  final int cost;

  /// The position on missed days.
  final Debt debt;

  /// The part of [cost] that repays debt.
  final int surcharge;

  /// False when the date went back past a settled day.
  final bool clockTrusted;

  /// The gate's answer.
  final Verdict verdict;

  /// The ledger's balance.
  final BalanceView balance;

  /// The suggestions.
  final PoolView pool;

  /// The current unit and phase, read like the lock reads it.
  final UnitStatus unit;
}
