/// Notices a clock that was set back (`_clock_guard.py`).
///
/// The cheapest way round the gate is no edit at all: set the date to a day
/// that is already paid, and the gate finds its own signed charge. So a date
/// before the last charged day settles nothing.
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';

/// The newest day the gate charged. A charge with an unreadable day is
/// skipped and logged: one bad row must not switch the check off.
Day? latestCharged(Ledger ledger) {
  Day? latest;
  for (final entry in ledger.ofKind(Kind.charge)) {
    final day = Day.parse(entry.day);
    if (day == null) {
      guardLog(
        "ledger entry ${entry.id} has an unparsable day '${entry.day}': "
        'ignored for the clock check',
      );
    } else if (latest == null || latest < day) {
      latest = day;
    }
  }
  return latest;
}

/// Why [day] cannot be today, for the lock to show; null when it can.
String? clockFault(Ledger ledger, Day day) {
  final latest = latestCharged(ledger);
  if (latest == null || !(day < latest)) return null;
  guardLog(
    'system date ${day.key} is earlier than the most recently charged day '
    '${latest.key}: an existing charge for today does not count',
  );
  return 'The system date (${day.key}) is earlier than the last day this gate '
      'settled (${latest.key}). Fix the clock, or use the escape hatch.';
}
