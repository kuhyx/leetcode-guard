import 'package:leetcode_guard/guard/delayed_plan.dart';
import 'package:leetcode_guard/guard/delayed_seen.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/twins.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

Map<String, Object?> _shape(DelayedPlan plan) => {
  'offers': [
    for (final offer in plan.offers)
      {
        'slug': offer.slug,
        'kind': offer.kind,
        'unit': offer.unit,
        'offered_at': offer.offeredAt,
      },
  ],
  'held': plan.held.toList()..sort(),
  'solves': [
    for (final solve in plan.solves)
      {
        'slug': solve.slug,
        'kind': solve.kind,
        'unit': solve.unit,
        'offered_at': solve.offeredAt,
        'submission_id': solve.submissionId,
        'solved_at': solve.solvedAt,
      },
  ],
  'unrecorded': [for (final offer in plan.unrecorded) offer.slug],
  'delayed': [
    for (final (slug, at) in plan.delayed) [slug, at],
  ],
  'requeued': plan.requeued,
};

// Python's `%g` of the times used here.
String _short(double at) => at == at.roundToDouble() ? '${at.toInt()}' : '$at';

void main() {
  test('plans like Python', () {
    for (final row in golden('delayed_plan').cast<Map<String, dynamic>>()) {
      final found = planDelayed(
        checks: row['checks'] == null
            ? null
            : DelayedChecks.parse(row['checks']),
        gateAt: (row['gate_at'] as num?)?.toDouble(),
        twins: [
          for (final twin in row['twins'] as List<dynamic>)
            if (twin case [
              final String keep,
              final String hold,
              final String module,
            ])
              (keep: keep, hold: hold, module: module),
        ],
        credits: {
          for (final MapEntry(:key, :value)
              in (row['credits'] as Map<String, dynamic>).entries)
            key: [
              for (final at in (value as List<dynamic>).cast<num>())
                (id: '$key${_short(at.toDouble())}', at: at.toDouble()),
            ],
        },
        seen: {
          for (final MapEntry(:key, :value)
              in (row['seen'] as Map<String, dynamic>).entries)
            key: Seen.parse(value)!,
        },
        solved: {...(row['solved'] as List<dynamic>).cast<String>()},
        now: (row['now'] as num).toDouble(),
      );
      expect(_shape(found), row['plan']);
    }
  });

  test('reads the files like Python', () {
    catchLog();
    for (final row in golden('delayed_read').cast<Map<String, dynamic>>()) {
      final home = tempHome();
      final root = home.data('plan');
      for (final MapEntry(:key, :value)
          in (row['files'] as Map<String, dynamic>).entries) {
        put('$root/$key', value as String);
      }
      final ledger = Ledger(keyReadable: true);
      ledger.entries['ac:1'] = const LedgerEntry(
        id: 'ac:1',
        kind: Kind.credit,
        day: '2026-12-24',
        createdAt: '',
        amount: 1,
        detail: {'title_slug': 'k', 'submitted_at': '1'},
        verified: true,
      );
      final found = readPlan(
        ledger,
        {'k'},
        now: 30 * 86400,
        paths: (
          checks: '$root/checks.json',
          curriculum: '$root/curriculum.json',
          tutor: '$root/tutor',
          seen: '$root/seen.json',
        ),
      );
      expect(_shape(found), row['plan']);
    }
  });

  test('a failure offers nothing', () {
    final log = catchLog();
    final found = readPlan(
      _Broken(),
      const {},
      now: 0,
      paths: (checks: '', curriculum: '', tutor: '', seen: ''),
    );
    expect(found.offers, isEmpty);
    expect(log.last, contains('offering none'));
  });
}

class _Broken extends Ledger {
  new() : super(keyReadable: true);

  @override
  Map<String, LedgerEntry> get entries => throw StateError('broken');
}
