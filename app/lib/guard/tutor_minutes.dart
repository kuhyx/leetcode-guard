/// The tutor's signed minutes of one day (`_tutor_minutes.py`).
///
/// Lesson minutes count on the current unit's modules only, review minutes on
/// any module a unit has. A row says which it is, so a review on the current
/// unit is not paid twice. earned_time reads the same rows by the same rules.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

/// The local day of [seconds] since 1970; null when no clock can show it.
Day? localDay(num seconds) {
  // The furthest moment a DateTime can hold, in seconds.
  if (seconds.abs() > 8.64e12) return null;
  return Day.local(
    DateTime.fromMicrosecondsSinceEpoch((seconds * 1e6).round()),
  );
}

/// The minutes in [rows] that ended on [day].
class TutorMinutes {
  /// The minutes in [rows], which must be verified, on [day].
  const new(this.rows, this.day);

  /// How long after a module was done its last lesson may end and still pay:
  /// the tutor writes the two rows one after the other.
  static const untilSlack = 2;

  /// The tutor's signed rows.
  final List<Row> rows;

  /// The local day.
  final Day day;

  /// Lesson minutes on [modules] of [subject] that ended after [since] and
  /// before [until], in seconds since 1970.
  int lessons(
    String subject,
    List<String> modules, {
    double? since,
    double? until,
  }) => _paid(
    (card, ended, {required review}) =>
        !review &&
        card.$1 == subject &&
        modules.contains(card.$2) &&
        (since == null || ended >= since) &&
        (until == null || ended <= until + untilSlack),
  );

  /// Review minutes on any of [cards].
  int reviews(Set<ModuleKey> cards) =>
      _paid((card, _, {required review}) => review && cards.contains(card));

  /// A row written twice has one id and pays once, at its smaller count; of
  /// the two only those that count here are looked at.
  int _paid(
    bool Function(ModuleKey card, num ended, {required bool review}) counts,
  ) {
    final byId = <Object, int>{};
    var unnamed = 0;
    for (final row in rows) {
      if (row
          case {
            'kind': 'credit' || 'leetcode_theory',
            'detail': {
              'minutes': final int minutes,
              'ended_at': final num ended,
              'subject': final String subject,
              'module': final String module,
            },
          }
          when minutes > 0) {
        final review = (row['detail']! as Row)['activity'] == 'review';
        if (!counts((subject, module), ended, review: review) ||
            localDay(ended)?.key != day.key) {
          continue;
        }
        if (row['entry_id'] case final id?) {
          byId[id] = min(minutes, byId[id] ?? minutes);
        } else {
          unnamed += minutes;
        }
      }
    }
    return byId.values.fold(unnamed, (sum, minutes) => sum + minutes);
  }
}
