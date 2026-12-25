/// Lock the PC today, or not (`_gate.py`, `_gate_state.py`).
///
/// [decide] only reads what it is given; [GateDecision.apply] writes.
library;

import 'package:leetcode_guard/guard/balance.dart';
import 'package:leetcode_guard/guard/clock_guard.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// The verdicts; [label] is the word in the snapshot and the status output.
enum GateState {
  /// The gate is not in force yet.
  notStarted('not-started'),

  /// An earlier run settled today.
  alreadyCharged('already-charged'),

  /// There was enough credit, and this run spends it.
  chargedNow('charged'),

  /// Not enough credit: solve something.
  insufficient('locked'),

  /// The date went back past a settled day.
  clockUntrusted('locked-clock'),

  /// A free day: no lock, no charge.
  freeDay('free-day'),

  /// A sick day that does not keep this gate: no lock, no charge, no debt.
  sickDay('sick-day'),

  /// A focus project takes this gate's place: no lock, no charge, no debt.
  focusDay('focus-day');

  new(this.label);

  /// The word other programs read.
  final String label;

  /// Whether the PC is locked.
  bool get locked => this == insufficient || this == clockUntrusted;
}

/// What [decide] is told about today; the defaults are an ordinary day.
class DayContext {
  /// What is known about today.
  const new({
    this.freeDay = false,
    this.debt = Debt.none,
    this.workdayPenalty = false,
    this.sickDay = false,
    this.focusDay,
    this.levels,
  });

  /// Whether it is in the shared free-day list.
  final bool freeDay;

  /// The missed days.
  final Debt debt;

  /// Whether a missed alarm took today's Tue-Thu discount. Not asked on a
  /// sick or a focus day.
  final bool workdayPenalty;

  /// Whether it is a sick day that does not keep this gate.
  final bool sickDay;

  /// The focus project that takes this gate's place today.
  final String? focusDay;

  /// Difficulty by problem; null counts every solve as 1.
  final Map<String, String>? levels;

  ({int cost, int extra}) _price(Day day) {
    final extra = debt.surchargeOn(day);
    if (focusDay != null) return (cost: 0, extra: extra);
    final price = workdayPenalty && !sickDay
        ? pricingFor(day).penalisedCost(day)
        : dayCost(day);
    return (cost: price + extra, extra: extra);
  }
}

/// The verdict, and what is needed to explain it or to carry it out.
class GateDecision {
  /// A verdict of [decide].
  const new({
    required this.state,
    required this.day,
    required this.cost,
    required this.balance,
    required this.debt,
    required this.reason,
    this.needed = 0,
    this.charge,
  });

  /// The verdict.
  final GateState state;

  /// The day it is for.
  final Day day;

  /// Today's price with the debt's extra credit.
  final int cost;

  /// What there is to spend.
  final Balance balance;

  /// The missed days.
  final Debt debt;

  /// One sentence of why.
  final String reason;

  /// How many credits are missing.
  final int needed;

  /// The entry to write, for [GateState.chargedNow] only.
  final LedgerEntry? charge;

  /// Writes the charge, if there is one, into [ledger] and to [path]; says
  /// whether anything was written.
  bool apply(Ledger ledger, String path) {
    final charge = this.charge;
    if (charge == null) return false;
    ledger.append([charge]);
    return ledger.save(path);
  }
}

/// Whether [day] is settled, can be settled now, or stays locked.
///
/// The clock comes first: on a wrong date neither a charge nor a free day
/// says anything about today.
GateDecision decide(
  Ledger ledger, {
  required Day day,
  required DateTime now,
  required HmacKey? key,
  DayContext context = const DayContext(),
}) {
  final balance = Balance.of(ledger, context.levels);
  final (:cost, :extra) = context._price(day);

  GateDecision verdict(
    GateState state,
    String reason, {
    int needed = 0,
    LedgerEntry? charge,
  }) => GateDecision(
    state: state,
    day: day,
    cost: cost,
    balance: balance,
    debt: context.debt,
    reason: reason,
    needed: needed,
    charge: charge,
  );

  if (clockFault(ledger, day) case final fault?) {
    return verdict(GateState.clockUntrusted, fault, needed: cost);
  }
  if (context.freeDay) return verdict(GateState.freeDay, 'today is a free day');
  if (context.focusDay case final project?) {
    return verdict(GateState.focusDay, 'focus day: $project');
  }
  if (context.sickDay) return verdict(GateState.sickDay, 'today is a sick day');
  if (day < gateStart) {
    return verdict(
      GateState.notStarted,
      'the gate does not start until ${gateStart.key}',
    );
  }
  if (ledger.has('charge:${day.key}')) {
    return verdict(GateState.alreadyCharged, 'today is already paid for');
  }
  final costs = context.debt.costPhrase(day, cost);
  final have = '${balance.available} credits available';
  if (balance.available < cost) {
    return verdict(
      GateState.insufficient,
      '$have but $costs',
      needed: cost - balance.available,
    );
  }
  return verdict(
    GateState.chargedNow,
    '$have, $costs',
    charge: EntryMaker(now: now, key: key).charge(day, surcharge: extra),
  );
}
