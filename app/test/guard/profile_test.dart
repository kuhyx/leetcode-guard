import 'package:leetcode_guard/guard/profile.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'profile_shown.dart';

void main() {
  test('the query is the one Python sends', () {
    final row = golden('net2_profile_query').single as Map<String, dynamic>;
    expect(profileQuery, row['query']);
    expect(progressVariables('kuhy'), row['variables']);
  });

  test('an answer is parsed as Python parses it', () {
    catchLog();
    for (final row in golden('net2_profile_parse')) {
      final expected = row as Map<String, dynamic>;
      expect(
        shown(parseProfile(expected['data'], fetchedAt: 12.5, creditCount: 3)),
        expected['profile'],
        reason: '${expected['data']}',
      );
    }
  });

  test('a calendar is read whole or not at all, as in Python', () {
    final log = catchLog();
    for (final row in golden('net2_profile_calendar')) {
      final expected = row as Map<String, dynamic>;
      expect(
        pairs(parseCalendar(expected['raw'])),
        expected['days'],
        reason: '${expected['raw']}',
      );
    }
    expect(log, contains(startsWith('submission calendar is not JSON: ')));
  });

  test('a time past the year 9999 makes the calendar unreadable', () {
    final log = catchLog();
    for (final key in ['253402300800', '99999999999999999999']) {
      expect(
        parseCalendar({
          'submissionCalendar': {key: 1},
        }),
        isNull,
      );
    }
    expect(log.first, "submission calendar holds '253402300800': 1");
  });

  test('the acceptance is rounded as Python rounds it', () {
    for (final row in golden('net2_profile_rates')) {
      final [accepted, tried, rate] = row as List<dynamic>;
      Object rows(Object? count) => [
        {'difficulty': 'All', 'submissions': count},
      ];
      final data = {
        'allQuestionsCount': _counts,
        'matchedUser': {
          'submitStatsGlobal': {
            'acSubmissionNum': [..._counts, ...rows(accepted) as List],
            'totalSubmissionNum': rows(tried),
          },
        },
      };
      // The first `All` row counts, so the counts must have none.
      expect(
        parseProfile(data, fetchedAt: 0)!.acceptanceRate,
        rate,
        reason: '$accepted / $tried',
      );
    }
  });

  test('streaks are counted as Python counts them', () {
    for (final row in golden('net2_profile_streaks')) {
      final expected = row as Map<String, dynamic>;
      final runs = streaks(
        (expected['calendar'] as Map).cast<String, int>(),
        DateTime.parse(expected['today'] as String),
      );
      expect(
        [runs.current, runs.longest],
        expected['runs'],
        reason: '${expected['calendar']}',
      );
    }
  });
}

const List<Map<String, Object>> _counts = [
  {'difficulty': 'Easy', 'count': 1},
  {'difficulty': 'Medium', 'count': 1},
  {'difficulty': 'Hard', 'count': 1},
];
