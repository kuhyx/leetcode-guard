import 'package:leetcode_guard/guard/balance.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/tomorrow.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('the line and the note as in Python', () {
    final rows = golden('session_tomorrow').cast<Map<String, dynamic>>();
    expect(rows, hasLength(GateState.values.length));
    for (final row in rows) {
      final day = Day.parse(row['day'] as String)!;
      final decision = GateDecision(
        state: GateState.values.firstWhere((s) => s.label == row['state']),
        day: day,
        cost: 0,
        balance: Balance.of(Ledger(keyReadable: true)),
        debt: Debt.none,
        reason: 'because',
        needed: 3,
      );
      expect(summary(decision), row['summary']);
      final [year, month, date] = day.key.split('-').map(int.parse).toList();
      expect(tomorrowNote(DateTime(year, month, date, 12)), row['note']);
    }
  });

  test('the clock is a day ahead', () {
    final now = DateTime.utc(2026, 12, 31, 9);
    expect(tomorrowNow(() => now), DateTime.utc(2027, 1, 1, 9));
  });
}
