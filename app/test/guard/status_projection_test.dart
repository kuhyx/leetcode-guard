import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/status.dart';
import 'package:leetcode_guard/guard/status_model.dart';
import 'package:leetcode_guard/guard/status_projection.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('the report says what Python says', () async {
    catchLog();
    final home = tempHome();
    put(home.freeDays, _days('free', ['2026-12-28', '2027-01-01']));
    put(home.sickDays, _days('sick', ['2026-12-30']));
    final paths = (
      delayed: (
        checks: home.data('checks.json'),
        curriculum: home.data('curriculum.json'),
        tutor: home.tutor,
        seen: home.data('seen.json'),
      ),
      phase: home.phase,
    );
    final base = await gatherStatus(
      files: home,
      paths: paths,
      key: null,
      now: goldenNow,
    );
    final rows = golden('status2_projection').cast<Map<String, dynamic>>();
    final standard = ProjectionInputs.standard(Day(2026, 12, 25));
    expect([standard.targetText, standard.priceText], rows.first['standard']);
    const progress = Progress(
      solved: {'Easy': 100, 'Medium': 40, 'Hard': 3},
      total: {'Easy': 900, 'Medium': 1900, 'Hard': 850},
      fetchedAt: 1798000000,
    );
    for (final row in rows.skip(1)) {
      final [String day, bool charged, int available, int debt] =
          row['facts'] as List<dynamic>;
      final [String target, String price, Map<String, dynamic> goals] =
          row['typed'] as List<dynamic>;
      final report = buildReport(
        StatusSnapshot(
          day: day,
          weekday: base.weekday,
          cost: base.cost,
          debt: Debt(owed: debt, repaid: 0, missedDays: 0),
          surcharge: 0,
          clockTrusted: true,
          verdict: Verdict(
            state: base.verdict.state,
            locked: true,
            reason: '',
            needed: 0,
            chargedToday: charged,
          ),
          balance: BalanceView(
            credits: available,
            charged: 0,
            available: available,
            integrityOk: true,
            tampered: 0,
            discounted: 0,
            unparsable: 0,
          ),
          pool: base.pool,
          unit: base.unit,
        ),
        row['known'] as bool ? progress : null,
        ProjectionInputs(
          targetText: target,
          priceText: price,
          goalTexts: goals.cast<String, String>(),
        ),
        files: home,
        now: goldenNow,
      );
      expect(
        [report.nowLines(), report.thenLines(), report.goalLines()],
        row['lines'],
        reason: '${row['typed']}',
      );
    }
  });

  test('the live counts fall back to the mirror, then to nothing', () async {
    final log = catchLog();
    final home = tempHome();
    expect(cachedProgress(home), isNull);
    Asker open(files) => (
      post: (query, variables) async => const Answer(transportError: 'x'),
      signIn: const SignIn(''),
      username: 'u',
    );
    expect(await fetchLiveProgress(home, now: goldenNow, open: open), isNull);
    expect(log.last, 'no solve progress available, live or cached');
  });
}

Map<String, Object> _days(String state, List<String> days) => {
  for (final day in days)
    day: {
      'id': day,
      'fields': {
        'state': [state, '2026-08-01T10:00:00.000Z-0000-pc'],
      },
      'deleted': false,
    },
};
