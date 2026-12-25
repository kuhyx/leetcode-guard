import 'dart:convert';

import 'package:leetcode_guard/guard/flagged_cli.dart';
import 'package:leetcode_guard/guard/solve_report.dart';
import 'package:leetcode_guard/guard/solve_times.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

final _stamp = RegExp(r'\d{4}-\d\d-\d\dT[\d:.]+[+-]\d\d:\d\d');

void main() {
  test('reports and prints what Python does', () {
    for (final row in golden('histc_report').cast<Map<String, Object?>>()) {
      final files = tempHome();
      put(files.ledger, row['ledger']! as String);
      put(files.data('attempts.json'), row['attempts']! as String);
      final cleared = (row['cleared']! as List).cast<String>();
      for (final (i, slug) in cleared.indexed) {
        put(
          '${files.coachSessions}/2026-12-2${i}_$slug.jsonl',
          '{"event":"session_finished"}\n',
        );
      }
      final now = DateTime.fromMillisecondsSinceEpoch(
        (row['now']! as int) * 1000,
        isUtc: true,
      );
      List<String> run({required bool asJson}) {
        final out = <String>[];
        final code = flaggedCommand(
          files,
          asJson: asJson,
          key: goldenKey,
          now: now,
          out: out.add,
        );
        expect(code, 0);
        return out;
      }

      final report = loadReport(
        files,
        key: goldenKey,
        now: now,
        cleared: cleared.toSet(),
      );
      expect(
        jsonDecode(jsonEncode(report).replaceAll(_stamp, 'T')),
        jsonDecode(row['json']! as String),
      );
      if (cleared.isEmpty) {
        expect(run(asJson: false), row['printed']);
        expect(run(asJson: true).single.replaceAll(_stamp, 'T'), row['json']);
      }
    }
  });

  test('takes the clock and prints to stdout by default', () {
    final files = tempHome();
    catchLog();
    expect(loadReport(files, key: goldenKey)['measured'], isEmpty);
    expect(flaggedCommand(files, asJson: false, key: goldenKey), 0);
  });

  test('active time counts gaps up to five minutes', () {
    expect(activeSeconds([300, 0], 601), 300);
    expect(activeSeconds([], 5), 0);
  });
}
