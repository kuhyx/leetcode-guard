/// What the missed days are owed, and what is repaid of it (`_debt.py`).
///
/// Never stored: a past day with no charge is owed at its price, unless it
/// was free or sick. So deleting the ledger makes the debt bigger. While any
/// is left, a day costs one credit more, and that credit is the repayment.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';

/// The first day that can be owed, and the first the gate was in force.
final gateStart = Day(2026, 8, 4);

/// How many credits more a day costs while debt is left.
const surcharge = 1;

/// The position on missed days, in credits.
class Debt {
  /// A position as counted by [Debt.of].
  const new({
    required this.owed,
    required this.repaid,
    required this.missedDays,
  });

  /// The debt on the morning of [day]: today is not owed before it is over.
  ///
  /// Repayments follow the credit rule, as they too are in his favour: only
  /// a trusted charge repays, though every charge counts as spent.
  factory of(
    Ledger ledger, {
    required Day day,
    required bool Function(Day) isFree,
    required bool Function(Day) isSick,
    Day? start,
  }) {
    final first = start ?? gateStart;
    final charged = <String>{};
    var repaid = 0;
    for (final entry in ledger.ofKind(Kind.charge)) {
      charged.add(entry.day);
      final on = Day.parse(entry.day);
      if (on == null || on < first || !ledger.trusts(entry)) continue;
      repaid += max(0, entry.amount - dayCost(on));
    }
    var owed = 0;
    var missed = 0;
    for (var past = first; past < day; past = past.plus(1)) {
      if (charged.contains(past.key) || isFree(past) || isSick(past)) continue;
      owed += dayCost(past);
      missed++;
    }
    return Debt(owed: owed, repaid: repaid, missedDays: missed);
  }

  /// No debt: the demo.
  static const none = Debt(owed: 0, repaid: 0, missedDays: 0);

  /// The price of every missed day, added up.
  final int owed;

  /// The extra credits paid so far.
  final int repaid;

  /// How many days [owed] is made of.
  final int missedDays;

  /// What is left to repay; paying too much earns nothing.
  int get outstanding => max(0, owed - repaid);

  /// What [day] costs extra because of the debt.
  int surchargeOn(Day day) =>
      outstanding > 0 && surchargeApplies(day) ? surcharge : 0;

  /// `Monday costs 4 (3 +1 debt)`: a price that grew must say why.
  String costPhrase(Day day, int cost) {
    // A day that costs nothing owes no extra.
    final extra = min(surchargeOn(day), cost);
    final plain = '${day.weekdayName} costs $cost';
    return extra == 0 ? plain : '$plain (${cost - extra} +$extra debt)';
  }

  /// `22 credits outstanding (18 missed days owed 22, 0 repaid)`.
  String get summary =>
      '$outstanding credits outstanding ($missedDays missed '
      'day${missedDays == 1 ? '' : 's'} owed $owed, $repaid repaid)';

  /// The lock's one sentence: what is owed, and how it goes away.
  String get line => outstanding == 0
      ? 'No debt -- on track'
      : 'Debt: $summary -- +$surcharge on Mon/Fri/Sat/Sun until repaid';
}
