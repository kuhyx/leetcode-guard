/// The day's minutes that pay: 12 of them are one credit (`_theory_pool.py`).
///
/// Lesson minutes of the current unit and review minutes of any unit share
/// one counter. When the unit changes during the day, the review minutes that
/// the other unit's credits used up are taken off, so none pays twice. Each
/// credit notes how many it used.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_minutes.dart';

/// How many minutes make one credit.
const minutesPerCredit = 12;

/// The tutor's file of minutes, in its folder.
const tutorLedgerFile = 'ledger.json';

/// Today's minutes for the current unit.
class MinutePool {
  /// Minutes of [lessons] and [freeReviews].
  const new({required this.lessons, required this.freeReviews});

  /// Lesson minutes on the unit's own modules.
  final int lessons;

  /// Review minutes that no other unit's credit used up.
  final int freeReviews;

  /// What the credits are cut from.
  int get total => lessons + freeReviews;
}

/// The name a credit for [state] carries; with every unit finished only
/// reviews are left.
String creditLabel(PhaseState state) =>
    state.phase == Phase.none ? 'review' : state.unit;

/// The start of the ids of [day]'s minute credits.
String minuteCreditPrefix(Day day) => 'theory:${day.key}:';

/// [day]'s minute credits in [ledger], trusted or not.
List<LedgerEntry> mintedToday(Ledger ledger, Day day) => [
  for (final entry in ledger.entries.values)
    if (entry.id.startsWith(minuteCreditPrefix(day))) entry,
];

/// How many of [today]'s credits carry the name [label].
int mintedFor(List<LedgerEntry> today, String label) =>
    today.where((entry) => entry.detail['unit'] == label).length;

int _count(String? text) =>
    text != null && RegExp(r'^[0-9]+$').hasMatch(text) ? int.parse(text) : 0;

/// The review minutes that [today]'s credits with another name than [label]
/// used up. A later credit used at least what an earlier one did, so the one
/// with the most minutes says it for its name. An edited row pays nobody, so
/// it uses nothing up either.
int spentElsewhere(Ledger ledger, List<LedgerEntry> today, String label) {
  final best = <String, (int minutes, int reviews)>{};
  for (final entry in today) {
    final other = entry.detail['unit'] ?? '';
    if (other == label || !ledger.trusts(entry)) continue;
    final minutes = _count(entry.detail['minutes']);
    final reviews = _count(entry.detail['reviews']);
    final (most, spent) = best[other] ?? (0, 0);
    if (minutes > most || (minutes == most && reviews > spent)) {
      best[other] = (minutes, reviews);
    }
  }
  return best.values.fold(0, (sum, seen) => sum + seen.$2);
}

/// [day]'s minutes for [state], or null (logged) when the tutor's minutes or
/// the units cannot be read. Lessons also need the phase file, which says
/// when the unit's theory began; without it they are 0.
MinutePool? payingPool(
  PhaseState state,
  Ledger ledger, {
  required Day day,
  required Curriculum? curriculum,
  required TutorFiles tutor,
  required PhaseFile phaseFile,
}) {
  final rows = tutor.signedRows(tutorLedgerFile);
  if (rows == null || curriculum == null) return null;
  final minutes = TutorMinutes(rows, day);
  final reviews = minutes.reviews({
    for (final unit in curriculum.units)
      for (final module in unit.modules) (unit.subject, module),
  });
  final since = state.phase == Phase.none || state.modules.isEmpty
      ? null
      : phaseFile.since(state);
  final spent = spentElsewhere(
    ledger,
    mintedToday(ledger, day),
    creditLabel(state),
  );
  return MinutePool(
    lessons: since == null
        ? 0
        : minutes.lessons(
            state.subject,
            state.modules,
            since: since,
            until: state.doneAt,
          ),
    freeReviews: max(0, reviews - spent),
  );
}
