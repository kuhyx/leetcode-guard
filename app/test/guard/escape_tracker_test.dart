import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/network_incident.dart';
import 'package:leetcode_guard/guard/status_extra.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

const _limits = EscapePolicy(
  name: 'network-incident',
  perWeek: incidentBudget,
  perMonth: incidentBudget,
  perQuarter: incidentBudget,
  lockoutSeconds: incidentLockoutSeconds,
);

final _today = Day(2026, 12, 24);

/// The status of [tracker] in Python's words.
Map<String, Object?> _budget(EscapeTracker tracker) {
  final status = BudgetStatus(tracker, 'Hatch', today: _today);
  return {
    'label': status.label,
    'used_7': status.week,
    'used_30': status.month,
    'used_90': status.quarter,
    'limit_7': status.policy.perWeek,
    'limit_30': status.policy.perMonth,
    'limit_90': status.policy.perQuarter,
    'exhausted': status.exhausted,
    'next_wait_seconds': status.nextWaitSeconds,
    'summary': status.summary,
  };
}

const EscapeDraft _good = (
  reason: 'down',
  onset: 'now',
  severity: 1,
  description: '',
);

void main() {
  test('budgets, waits and the written history are as in Python', () {
    catchLog();
    for (final (index, row) in golden(
      'escapes',
    ).cast<Map<String, Object?>>().indexed) {
      final path = tempHome().data('escape_history.json');
      if (row['file'] case final String text) put(path, text);
      final tracker = EscapeTracker(
        row['policy'] == 'guard' ? guardEscape : _limits,
        path,
        row['key'] == true ? goldenKey : null,
      );
      final [elapsed, unverifiable] = (row['waited']! as List).cast<double>();
      final draft = switch (row['draft']) {
        {
          'reason': final String reason,
          'onset': final String onset,
          'severity': final int severity,
          'description': final String description,
        } =>
          (
            reason: reason,
            onset: onset,
            severity: severity,
            description: description,
          ),
        _ => fail('case $index has no draft'),
      };
      final answer = {
        'tampered': tracker.tampered,
        'before': _budget(tracker),
        'offered': tracker.offered(
          today: _today,
          elapsedSeconds: elapsed,
          unverifiableSeconds: unverifiable,
        ),
        'complaint': EscapeTracker.complaint(draft),
        if (row['complaint'] == null) ...{
          'saved': tracker.record(draft, today: _today),
          'after': File(path).readAsStringSync(),
          'recent': tracker.recent.length,
          'budget': _budget(tracker),
        },
      };
      expect(answer, {
        for (final key in answer.keys) key: row[key],
      }, reason: 'case $index');
    }
  });

  test('a file that is no text has no uses, and one in the way is said', () {
    final log = catchLog();
    final home = tempHome();
    final path = home.data('a.json');
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([0xff, 0xfe]);
    expect(EscapeTracker(guardEscape, path, goldenKey).usedDays, isEmpty);
    put('${home.home}/file', '');
    final blocked = EscapeTracker(
      guardEscape,
      '${home.home}/file/b.json',
      goldenKey,
    );
    expect(blocked.record(_good, today: _today), isFalse);
    expect(log.last, startsWith('could not save escape history'));
  });

  test('a file with very many uses never makes the wait short', () {
    final path = tempHome().data('a.json');
    put(path, jsonEncode({'used_days': List.filled(70, _today.key)}));
    final tracker = EscapeTracker(guardEscape, path, goldenKey);
    expect(tracker.waitSeconds(today: _today), greaterThan(1 << 40));
  });

  test('a use counts for the day in UTC', () {
    expect(utcDay(DateTime.parse('2026-12-25T00:30:00+01:00')), _today);
  });
}
