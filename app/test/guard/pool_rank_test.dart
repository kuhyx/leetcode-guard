import 'package:leetcode_guard/guard/delayed_plan.dart';
import 'package:leetcode_guard/guard/pool_rank.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('ranks and re-adds like Python', () {
    for (final row in golden('pool_rank').cast<Map<String, dynamic>>()) {
      final problems = [
        for (final fields in row['pool'] as List<dynamic>)
          if (fields case [
            final String slug,
            final String difficulty,
            final num rate,
            final bool paid,
            final String? status,
          ])
            Problem(
              slug: slug,
              difficulty: difficulty,
              acceptance: rate.toDouble(),
              paidOnly: paid,
              status: status,
            ),
      ];
      final keys = row['keys'] as Map<String, dynamic>?;
      (int, int, int) lookUp(Problem problem) {
        final [a, b, c] = (keys![problem.slug] as List<dynamic>).cast<int>();
        return (a, b, c);
      }

      final key = keys == null ? null : lookUp;
      final plan = DelayedPlan(
        offers: [
          for (final offer in row['offers'] as List<dynamic>)
            if (offer case [final String slug, final String kind, final num at])
              (slug: slug, kind: kind, unit: 'u', offeredAt: at.toDouble()),
        ],
        held: {...(row['held'] as List<dynamic>).cast<String>()},
      );
      List<String> slugs(List<Problem> list) => [
        for (final problem in list) problem.slug,
      ];
      final ranked = rankPool(
        problems,
        solved: {...(row['solved'] as List<dynamic>).cast<String>()},
        block: key,
      );
      expect(slugs(ranked), row['ranked']);
      final kept = withoutHeld(ranked, plan);
      expect(slugs(kept), row['kept']);
      final (back, shown) = withRequeued(kept, problems, plan, key);
      expect(slugs(back), row['back']);
      expect([
        for (final (slug, at) in shown) [slug, at],
      ], row['shown']);
    }
  });
}
