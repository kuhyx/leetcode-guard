import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:leetcode_guard/guard/network_incident.dart';
import 'package:test/test.dart';

import 'golden.dart';

NetworkDiagnosis _diagnosis(String word) => NetworkDiagnosis(
  NetworkVerdict.values.firstWhere((verdict) => verdict.word == word),
  'why',
  0,
  const [],
);

void main() {
  test('every verdict and wait gives the policy of Python', () {
    final log = catchLog();
    for (final row in golden('net_policies')) {
      final {'verdict': String word, 'lockout': int lockout} =
          row as Map<String, dynamic>;
      var asked = 0;
      log.clear();
      final policy = decidePolicy(
        _diagnosis(word),
        lockoutSeconds: () {
          asked++;
          return lockout;
        },
      );
      expect(
        [
          asked,
          policy.unlockNow,
          policy.requireForm,
          policy.waitSeconds,
          policy.message,
          log,
        ],
        [
          for (final key in [
            'asked',
            'unlockNow',
            'requireForm',
            'wait',
            'message',
            'log',
          ])
            row[key],
        ],
        reason: '$word $lockout',
      );
    }
  });

  test('an incident is recorded or refused as Python does', () {
    final log = catchLog();
    for (final row in golden('net_records')) {
      final {'verdict': String word, 'saved': bool saved} =
          row as Map<String, dynamic>;
      final asked = <String>[];
      log.clear();
      final answer = recordIncident(
        reason: 'the router died',
        diagnosis: _diagnosis(word),
        validate: () {
          asked.add('validate');
          return row['complaint'] as String?;
        },
        record: () {
          asked.add('record');
          return saved;
        },
      );
      expect([answer, asked, log], [row['answer'], row['asked'], row['log']]);
    }
  });

  test('the limits are those of Python', () {
    expect(golden('net_incident_limits').single, {
      'budgets': [incidentBudget, incidentBudget, incidentBudget],
      'lockout': incidentLockoutSeconds,
      'cap': incidentLockoutCapSeconds,
      'chars': justificationMinChars,
      'review': historyReviewCount,
    });
  });
}
