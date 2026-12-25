import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/status.dart';
import 'package:leetcode_guard/guard/status_text.dart';
import 'package:leetcode_guard/guard/status_unit.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

OrderPaths _paths(GuardFiles home) => (
  delayed: (
    checks: '${home.home}/plan/checks.json',
    curriculum: '${home.home}/plan/curriculum.json',
    tutor: home.tutor,
    seen: home.data('delayed_checks_seen.json'),
  ),
  phase: home.phase,
);

void main() {
  test('the snapshot of a home reads as Python reads it', () async {
    catchLog();
    for (final row in golden('status_snapshot').cast<Map<String, dynamic>>()) {
      final home = tempHome();
      for (final MapEntry(:key, :value)
          in (row['files'] as Map<String, dynamic>).entries) {
        put('${home.home}/$key', value as String);
      }
      final snapshot = await gatherStatus(
        files: home,
        paths: _paths(home),
        key: row['signed'] as bool ? goldenKey : null,
        now: DateTime.fromMillisecondsSinceEpoch(
          row['now'] as int,
          isUtc: true,
        ),
        limit: row['limit'] as int,
      );
      // The notes name the home, which differs from run to run.
      String anyHome(String text) =>
          text.replaceAll(RegExp('[^ "]*/$_cookies'), _cookies);
      expect(
        anyHome(plainJson(snapshotMap(snapshot))),
        anyHome(row['json'] as String),
      );
      expect(anyHome(formatStatus(snapshot)), anyHome(row['text'] as String));
      expect(unitMap(snapshot.unit), row['unit']);
      expect(snapshot.verdict.locked, row['locked']);
    }
  });

  test('--status prints the snapshot and exits 1 while locked', () async {
    catchLog();
    final home = tempHome();
    for (final (day, code) in [
      (DateTime.utc(2026, 8, 1, 12), 0),
      (DateTime.utc(2026, 12, 24, 12), 1),
    ]) {
      final printed = <String>[];
      final exit = await runStatus(
        files: home,
        paths: _paths(home),
        key: goldenKey,
        now: day,
        out: printed.add,
      );
      expect(exit, code);
      expect(printed.single, startsWith('day        ${day.year}-'));
    }
  });
}

const _cookies = '.config/leetcode_guard/cookies.json';
