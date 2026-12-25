/// Tomorrow's lock today, writing nothing: the clock, the line and the note
/// (`_tomorrow.py`).
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/glyphs.dart';

/// This moment one day on: the preview's clock, asked afresh each time.
DateTime tomorrowNow([DateTime Function() now = DateTime.now]) =>
    now().add(const Duration(days: 1));

/// One line on tomorrow: what it costs and what is still to earn.
String summary(GateDecision decision) {
  final day = decision.day;
  final when = 'tomorrow ${day.weekdayName} ${day.key}';
  if (decision.state == GateState.insufficient) {
    return '$when: ${decision.reason}; earn ${decision.needed} more to free it';
  }
  if (decision.state.locked) return '$when: locked -- ${decision.reason}';
  return '$when: free -- ${decision.state.label} (${decision.reason})';
}

/// The first note on the preview, so that it cannot be taken for today's lock:
/// today's sun, one day on, and which day that is.
String tomorrowNote(DateTime moment) {
  final day = Day.local(moment);
  final [_, month, date] = day.key.split('-');
  return '${Glyph.today}+1 ${day.weekdayName.substring(0, 3)} $date.$month';
}
