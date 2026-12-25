import 'dart:io';

import 'package:leetcode_guard/guard/delayed_sync.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('records and reports like Python', () async {
    catchLog();
    for (final row in golden('delayed_sync').cast<Map<String, dynamic>>()) {
      final home = tempHome();
      final root = home.data('plan');
      for (final MapEntry(:key, :value)
          in (row['files'] as Map<String, dynamic>).entries) {
        put('$root/$key', value as String);
      }
      final seen = File('$root/seen.json');
      for (final run in row['runs'] as List<dynamic>) {
        final line = await delayedLine(
          ledgerPath: '$root/ledger.json',
          key: goldenKey,
          paths: (
            checks: '$root/checks.json',
            curriculum: '$root/curriculum.json',
            tutor: '$root/tutor',
            seen: seen.path,
          ),
          now: DateTime.fromMicrosecondsSinceEpoch(
            ((row['now'] as num) * 1e6).toInt(),
          ),
        );
        final text = seen.existsSync() ? seen.readAsStringSync() : null;
        expect({'line': line, 'seen': text}, run);
      }
    }
  });

  test('a held lock skips the record', () async {
    catchLog();
    final home = tempHome();
    final held = FileLock.tryTake(home.data('seen.lock'))!;
    addTearDown(held.release);
    final line = await delayedLine(
      ledgerPath: home.ledger,
      key: goldenKey,
      paths: (checks: '', curriculum: '', tutor: '', seen: home.data('seen.x')),
      now: goldenNow,
      timing: LockTiming(timeout: Duration.zero, sleep: (_) async {}),
    );
    expect(line, '0 offered, 0 solved, 0 held');
  });
}
