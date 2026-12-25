import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/status_extra.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

LedgerEntry _entry(Map<String, Object?> row) => LedgerEntry(
  id: row['entry_id']! as String,
  kind: row['kind']! as String,
  day: row['day']! as String,
  createdAt: '',
  amount: row['amount']! as int,
  detail: (row['detail']! as Map<String, Object?>).cast(),
);

void main() {
  test('the ledger is counted as in Python', () {
    catchLog();
    for (final (index, row) in golden(
      'ledger_stats',
    ).cast<Map<String, Object?>>().indexed) {
      final rows = (row['entries']! as List).cast<Map<String, Object?>>();
      final stats = LedgerStats.of(
        Ledger(keyReadable: true)..append(rows.map(_entry)),
        today: Day(2026, 12, 24),
        limit: row['limit']! as int,
      );
      expect(
        {
          'total_entries': stats.entries,
          'credits_earned': stats.earned,
          'charges_spent': stats.spent,
          'seen_markers': stats.seen,
          'bootstrapped': stats.bootstrapped,
          'solves_today': stats.solvesToday,
          'solves_last_7_days': stats.solvesThisWeek,
          'recent_solves': [
            for (final (:day, :slug, :lang, :id) in stats.recentSolves)
              {'day': day, 'title_slug': slug, 'lang': lang, 'entry_id': id},
          ],
          'charged_days': stats.chargedDays,
          'first_entry_day': stats.firstDay,
        },
        row['stats'],
        reason: 'case $index',
      );
    }
  });

  test('the caches are as old as in Python', () {
    catchLog();
    for (final row in golden('caches').cast<Map<String, Object?>>()) {
      final path = tempHome().data('cache.json');
      if (row['file'] case final String text) put(path, text);
      final status = CacheStatus.read(
        path,
        'Pool',
        'rows',
        now: DateTime.fromMicrosecondsSinceEpoch(1798113600500000),
      );
      expect({
        'file': row['file'],
        'name': status.name,
        'exists': status.exists,
        'entries': status.entries,
        'age_days': status.ageDays,
        'summary': status.summary,
      }, row);
    }
  });
}
