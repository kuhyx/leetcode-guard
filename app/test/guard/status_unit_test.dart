import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/status_unit.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'view_fakes.dart';

void main() {
  test('the unit is worded as Python words it', () {
    for (final row in golden('view_status_unit').cast<Map<String, dynamic>>()) {
      final status = UnitStatus(
        view: FakeView(row['view'] as Map<String, dynamic>),
        creditsToday: row['today'] as int,
        creditsTotal: 9,
      );
      expect(unitMap(status), row['map']);
      expect(unitLines(status), row['lines']);
      expect(leadReason(status), row['reason']);
    }
  });

  test('an empty home has no theory credit and knows no unit', () {
    catchLog();
    final home = tempHome();
    final status = gatherUnit(
      Ledger.load(home.ledger, goldenKey),
      files: home,
      key: goldenKey,
      curriculum: null,
      day: Day(2026, 12, 24),
    );
    expect((status.creditsToday, status.creditsTotal), (0, 0));
    expect(unitMap(status)['solved'], isNull);
    expect(unitMap(status)['theory_minutes_today'], isNull);
  });
}
