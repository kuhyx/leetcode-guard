import 'package:leetcode_guard/guard/delayed_gate.dart';
import 'package:leetcode_guard/guard/twins.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  const checks = DelayedChecks(
    unit: 'u',
    subject: 's',
    module: 'm',
    slugs: ['a'],
    gateCards: ['c1', 'c2'],
  );

  test('the gate opens when Python opens it', () {
    final log = catchLog();
    for (final row in golden('pool_gate').cast<Map<String, dynamic>>()) {
      final root = tempHome().home;
      if (row['cards'] case final String text) {
        put('$root/subjects/s/cards.json', text);
      }
      if (row['log'] case final String text) put('$root/log.jsonl', text);
      expect(gateOpenedAt(checks, root), row['opened'], reason: '$row');
    }
    expect(log, anyElement(contains('gate card c1 is missing')));
    expect(log, anyElement(contains('are not an object')));
    expect(log, anyElement(endsWith('skipping an unreadable line')));
  });
}
