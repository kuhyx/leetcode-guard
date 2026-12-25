import 'package:leetcode_guard/guard/delayed_view.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('reads credits and hides like Python', () {
    final log = catchLog();
    final rows = golden('delayed_view').cast<Map<String, dynamic>>();
    final home = tempHome();
    put(home.ledger, rows.first['ledger'] as String);
    final credits = ledgerCredits(Ledger.load(home.ledger, goldenKey));
    expect({
      for (final MapEntry(key: slug, value: list) in credits.entries)
        slug: [
          for (final credit in list)
            {'submission_id': credit.id, 'at': credit.at},
        ],
    }, rows.first['credits']);
    expect(log, hasLength(1)); // the forged row

    for (final row in rows.skip(1)) {
      List<(String, double)> pairs(String name) => [
        for (final pair in row[name] as List<dynamic>)
          if (pair case [final String slug, final num at])
            (slug, at.toDouble()),
      ];
      final shown = viewSolved(
        {...(row['solved'] as List<dynamic>).cast<String>()},
        pairs('delayed'),
        pairs('solves'),
      );
      expect(shown.toList()..sort(), row['shown']);
    }
  });

  test('a credit without a readable time is logged and ignored', () {
    final log = catchLog();
    final ledger = Ledger(keyReadable: true);
    for (final (id, at) in [('ac:1', 'soon'), ('ac:2', null), ('ac:3', '7')]) {
      ledger.entries[id] = LedgerEntry(
        id: id,
        kind: Kind.credit,
        day: '2026-12-24',
        createdAt: '',
        amount: 1,
        detail: {'title_slug': 'add', 'submitted_at': ?at},
        verified: true,
      );
    }
    expect(ledgerCredits(ledger)['add'], [(id: '3', at: 7.0)]);
    expect(log, hasLength(2));
  });
}
