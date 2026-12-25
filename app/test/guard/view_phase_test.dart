import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'view_fakes.dart';

void main() {
  test('screens and routes are those of Python', () {
    final rows = golden('view_phase').cast<Map<String, dynamic>>();
    for (final row in rows.take(rows.length - 1)) {
      final view = row['view'];
      final due = row['due'];
      final screen = buildPhaseScreen(
        view is Map<String, dynamic> ? FakeView(view) : null,
        due is String
            ? DueRead(
                DueStatus.values.byName(due),
                count: 4,
                target: moduleKey(row['target']),
              )
            : null,
      );
      expect(screenRow(screen), row['screen']);
    }
    const key = ('algo', 'm1');
    expect([
      reworkRoute(key, 'two-sum'),
      editRoute('algo', 'c1'),
      reviewRoute(key),
    ], rows.last['routes']);
    expect([
      for (final url in rows.last['checked'] as List)
        isReviewRoute(url as String),
    ], rows.last['is_review']);
  });
}
