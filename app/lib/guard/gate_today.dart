/// Today's verdict, with everything looked up that `decide` is told
/// (`_gate_today.py`, `_workday_penalty.py`).
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/off_days.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Looks up the free, sick and focus days, the debt and the prices in
/// [files], then decides for [day]. Writes nothing.
///
/// A [demo] starts from an empty ledger each time, so every day would be
/// owed; it shows no debt.
GateDecision decideToday(
  Ledger ledger, {
  required Day day,
  required DateTime now,
  required HmacKey? key,
  required GuardFiles files,
  bool demo = false,
}) {
  final off = OffDays.read(files);
  final sick = off.isSick(day, Locker.leetcode);
  return decide(
    ledger,
    day: day,
    now: now,
    key: key,
    context: DayContext(
      freeDay: off.isFree(day),
      debt: demo
          ? Debt.none
          : Debt.of(
              ledger,
              day: day,
              isFree: off.isFree,
              isSick: off.standsDown,
            ),
      workdayPenalty: workdayPenalty(day, files: files, key: key, off: off),
      sickDay: sick,
      // On a sick day the sick day is the reason shown.
      focusDay: sick ? null : off.focusProject(day),
      levels: trustedLevels(Ledger.load(files.difficulty, key)),
    ),
  );
}

/// Whether a missed alarm took [day]'s Tue-Thu discount.
///
/// Only wake-alarm's signed word counts, and only for the day it names. It is
/// void when the alarm was off on the day it was missed: wake-alarm takes it
/// back itself, but up to 15 minutes later.
bool workdayPenalty(
  Day day, {
  required GuardFiles files,
  required HmacKey? key,
  required OffDays off,
}) {
  final note = readJsonObject(files.workdayPenalty);
  if (note == null) return false;
  if (key == null || !key.verify(note)) {
    guardLog('the workday penalty is not signed: ignored');
    return false;
  }
  if (note['penalty_date'] != day.key) return false;
  final issued = Day.parse('${note['issued_date']}');
  return issued == null || !off.isSick(issued, Locker.alarm);
}
