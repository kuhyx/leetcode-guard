import 'package:leetcode_guard/guard/attempt_queries.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('the question and the rows are as in Python', () async {
    catchLog();
    final [asked, ...rows] = golden('attempt_queries')
        .cast<Map<String, Object?>>();
    for (final row in rows) {
      final said = row['answer']! as Map<String, Object?>;
      Future<Answer> post(String query, Map<String, Object?> variables) async {
        expect(query, asked['query']);
        expect(variables, asked['variables']);
        return Answer(
          data: said['data'] as Map<String, Object?>?,
          errors: [...?(said['errors'] as List?)?.cast<String>()],
          transportError: said['transport'] as String?,
        );
      }

      final found = await fetchRecentSubmissions(post, 'kuhy');
      expect(
        found?.map((r) => [r.id, r.slug, r.status, r.at]).toList(),
        row['out'],
        reason: '$said',
      );
    }
  });

  test('the log says why it could not check', () async {
    final log = catchLog();
    for (final answer in const [
      Answer(transportError: 'HTTP 500'),
      Answer(errors: ['a', 'b']),
      Answer(),
      Answer(data: {'recentSubmissionList': 1}),
      Answer(
        data: {
          'recentSubmissionList': [1],
        },
      ),
    ]) {
      await fetchRecentSubmissions((_, _) async => answer, 'kuhy');
    }
    const unchecked = 'recentSubmissionList could not be checked:';
    const empty = 'HTTP 200 with no list (expired session or rate limit)';
    expect(log, [
      '$unchecked cannot reach LeetCode: HTTP 500',
      '$unchecked LeetCode rejected the query: a; b',
      '$unchecked $empty',
      '$unchecked a int where the list belongs',
      'recentSubmissionList: dropped 1 malformed row(s) of 1',
    ]);
  });
}
