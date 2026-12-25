import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/pool_fetch.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  final rows = golden('pool_fetch').cast<Map<String, dynamic>>();

  test('pages are put together as Python does it', () async {
    catchLog();
    for (final row in rows.where((row) => row.containsKey('script'))) {
      final script = (row['script'] as List).cast<Map<String, dynamic>>();
      final asked = <Object?>[];
      final got = await fetchPool(
        (query, variables) async {
          final spec = script[asked.length];
          asked.add(variables);
          return Answer(
            data: spec['data'] as Map<String, dynamic>?,
            errors: (spec['errors'] as List<dynamic>? ?? []).cast(),
            transportError: spec['transport'] as String?,
          );
        },
        pageSize: 2,
        maxPages: 3,
      );
      expect(asked, row['asked'], reason: '$row');
      expect([for (final one in got.problems) one.slug], row['slugs']);
      expect(got.total, row['total'], reason: '$row');
      expect(got.complete, row['complete'], reason: '$row');
      expect(got.reason, row['reason'], reason: '$row');
      expect(refreshFailedNote(got.reason), row['note']);
    }
  });

  test('a shortfall goes to the log', () async {
    final log = catchLog();
    await fetchPool(
      (query, variables) async => const Answer(transportError: 'gone'),
    );
    expect(log, ['pool fetch stopped: gone (kept 0 problems)']);
  });

  test('the notes read as in Python', () {
    for (final row in rows.where((row) => row.containsKey('age'))) {
      const pool = ProblemPool(problems: [], fetchedAt: 1000, complete: true);
      final age = (row['age'] as num).toDouble();
      expect(staleNote(pool, now: 1000 + age), row['stale'], reason: '$row');
    }
    for (final row in rows.where((row) => row.containsKey('count'))) {
      expect(ledgerNote(row['count'] as int), row['ledger']);
    }
  });
}
