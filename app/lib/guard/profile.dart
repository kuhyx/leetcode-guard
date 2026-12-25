/// The LeetCode profile of the Profile tab: its query and its reading
/// (`_profile.py`, `_profile_query.py`).
///
/// For display only: nothing that decides, charges or credits may read it. A
/// figure that cannot be read is null, never zero.
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/queries.dart';

/// The counts of the progress query, the submission calendar and the
/// acceptance, in one request. Ask it with `progressVariables`.
const profileQuery =
    '\nquery profile(\$username: String!) {'
    '$solvedCountsHead'
    '''
        submissions
      }
      totalSubmissionNum {
        difficulty
        count
        submissions
      }
    }
    userCalendar {
      streak
      totalActiveDays
      submissionCalendar
    }
  }
}
''';

/// One profile fetch.
class Profile {
  /// What was read at [fetchedAt].
  const new({
    required this.solved,
    required this.total,
    required this.calendar,
    required this.acceptanceRate,
    required this.fetchedAt,
    this.creditCount = 0,
  });

  /// Distinct problems solved per difficulty.
  final Map<String, int> solved;

  /// LeetCode's own denominator per difficulty.
  final Map<String, int> total;

  /// Submissions per UTC day (`YYYY-MM-DD`) over a rolling year, or null.
  final Map<String, int>? calendar;

  /// Accepted of all submissions in percent; null without submissions.
  final double? acceptanceRate;

  /// Unix seconds.
  final double fetchedAt;

  /// The gate's credit count at the fetch; another one means a solve.
  final int creditCount;
}

// The `submissions` of the `All` row.
int? _allSubmissions(Object? rows) {
  if (rows is! List) return null;
  for (final row in rows) {
    if (row case {'difficulty': 'All'}) {
      return switch (row['submissions']) {
        final int count when count >= 0 => count,
        _ => null,
      };
    }
  }
  return null;
}

// Python's round(x, 1): an exact half, which only a quarter can be, goes to
// the even side.
double _tenths(double value) => (value * 4) % 2 == 1
    ? double.parse(roundedEven(value * 10)) / 10
    : double.parse(value.toStringAsFixed(1));

double? _acceptance(Map<Object?, Object?> stats) {
  final accepted = _allSubmissions(stats['acSubmissionNum']);
  final attempted = _allSubmissions(stats['totalSubmissionNum']);
  if (accepted == null || attempted == null || attempted == 0) return null;
  return _tenths(100 * accepted / attempted);
}

final _digits = RegExp(r'^[0-9]+$');

/// The last second of the year 9999.
const _lastSecond = 253402300799;

/// `userCalendar` as submissions per UTC day. All or nothing: a hole would
/// silently break a streak.
Map<String, int>? parseCalendar(Object? raw) {
  if (raw is! Map) return null;
  var payload = raw['submissionCalendar'];
  if (payload is String) {
    try {
      payload = jsonDecode(payload);
    } on FormatException catch (error) {
      guardLog('submission calendar is not JSON: ${error.message}');
      return null;
    }
  }
  if (payload is! Map) return null;
  final days = <String, int>{};
  for (final MapEntry(:key, value: count) in payload.entries) {
    final text = '$key';
    final seconds = _digits.hasMatch(text)
        ? int.tryParse(text, radix: 10)
        : null;
    if (seconds == null ||
        seconds > _lastSecond ||
        count is! int ||
        count < 0) {
      guardLog("submission calendar holds '$key': $count");
      return null;
    }
    final day = DateTime.fromMillisecondsSinceEpoch(
      seconds * 1000,
      isUtc: true,
    ).toIso8601String().substring(0, 10);
    days[day] = (days[day] ?? 0) + count;
  }
  return days;
}

/// The answer to [profileQuery], or null when the counts cannot be read.
Profile? parseProfile(
  Object? data, {
  required double fetchedAt,
  int creditCount = 0,
}) {
  final progress = parseProgress(data, fetchedAt: fetchedAt);
  // A parsed progress has proved that both objects are there.
  final user = switch (data) {
    {'matchedUser': final Map<Object?, Object?> found} => found,
    _ => null,
  };
  if (progress == null || user == null) return null;
  return Profile(
    solved: progress.solved,
    total: progress.total,
    calendar: parseCalendar(user['userCalendar']),
    acceptanceRate: _acceptance(
      user['submitStatsGlobal']! as Map<Object?, Object?>,
    ),
    fetchedAt: fetchedAt,
    creditCount: creditCount,
  );
}

/// The current and the longest run of days with a submission. The current one
/// may end yesterday: it lives until the day that would break it is over.
/// [today] is a UTC date, as the calendar's days are.
({int current, int longest}) streaks(
  Map<String, int> calendar,
  DateTime today,
) {
  const day = Duration(days: 1);
  final present = {
    for (final MapEntry(:key, :value) in calendar.entries)
      if (value != 0) DateTime.parse('${key}T00:00:00Z'),
  };
  final date = DateTime.utc(today.year, today.month, today.day);
  var cursor = present.contains(date) ? date : date.subtract(day);
  var current = 0;
  while (present.contains(cursor)) {
    current++;
    cursor = cursor.subtract(day);
  }
  var longest = 0;
  var run = 0;
  DateTime? previous;
  for (final one in present.toList()..sort()) {
    run = previous != null && one.difference(previous) == day ? run + 1 : 1;
    if (run > longest) longest = run;
    previous = one;
  }
  return (current: current, longest: longest);
}
