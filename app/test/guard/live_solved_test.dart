import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/live_solved.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  final rows = golden('pool_live').cast<Map<String, dynamic>>();
  final answers = rows.first['answers'] as Map<String, dynamic>;

  Future<Answer> post(String query, Map<String, dynamic> variables) async {
    final spec = answers[variables['titleSlug']] as Map<String, dynamic>;
    return Answer(
      data: spec['data'] as Map<String, dynamic>?,
      errors: (spec['errors'] as List<dynamic>? ?? []).cast(),
      transportError: spec['transport'] as String?,
    );
  }

  List<int> counts(LiveSolved found) => [
    found.checked,
    found.recognised,
    found.attempted,
  ];

  test('one status is read as Python reads it', () {
    for (final row in rows.where((row) => row.containsKey('status'))) {
      expect(parseStatus(row['data']), row['status'], reason: '$row');
    }
  });

  test('a list of slugs is checked as Python checks it', () async {
    final log = catchLog();
    for (final row in rows.where((row) => row.containsKey('slugs'))) {
      final found = await checkSolved(post, (row['slugs'] as List).cast());
      expect(found.solved.toList()..sort(), row['solved'], reason: '$row');
      expect(counts(found), row['counts'], reason: '$row');
      expect(found.complete, row['complete'], reason: '$row');
      expect(found.signedIn, row['signedIn'], reason: '$row');
      expect(liveNote(found), row['note'], reason: '$row');
    }
    expect(log, anyElement(contains('failed: network error: refused')));
    expect(log, anyElement(contains('rejected: one; two')));
    expect(log, anyElement(contains('learned nothing about 2 problems')));
  });

  test('a shortlist is verified as Python verifies it', () async {
    catchLog();
    for (final row in rows.where((row) => row.containsKey('ranked'))) {
      final ranked = [
        for (final String slug in (row['ranked'] as List).cast())
          Problem(slug: slug, difficulty: 'Easy', acceptance: 1),
      ];
      final (kept, found) = await verifyLive(
        ranked,
        post: row['asking'] as bool ? post : null,
        limit: row['limit'] as int,
      );
      expect([for (final one in kept) one.slug], row['kept'], reason: '$row');
      expect(found.solved.toList()..sort(), row['solved'], reason: '$row');
      expect(counts(found), row['counts'], reason: '$row');
      expect(liveNote(found), row['note'], reason: '$row');
    }
  });
}
