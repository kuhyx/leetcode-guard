import 'dart:io';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/harvest.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/submission.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

SolveProbe probeOf(Object? subs) => subs == null
    ? const SolveProbe.unknown('cannot reach LeetCode: x')
    : SolveProbe.known([
        for (final sub in subs as List<dynamic>)
          if (sub case [
            final String id,
            final String title,
            final String slug,
            final int at,
            final String lang,
          ])
            AcSubmission(
              id: id,
              title: title,
              slug: slug,
              timestamp: at,
              lang: lang,
            ),
      ], '');

void chmod(String mode, String path) => Process.runSync('chmod', [mode, path]);

Map<String, Object?> run(String path, Map<String, dynamic> step) {
  final ledger = Ledger.load(path, goldenKey);
  final probe = probeOf(step['subs']);
  final day = Day.parse(step['day'] as String? ?? '2026-12-24')!;
  final make = EntryMaker(now: goldenNow, key: goldenKey);
  final out = <String, Object?>{'needs': needsSeeding(ledger)};
  final folder = File(path).parent.path;
  if (step['blocked'] == true) chmod('500', folder);
  try {
    if (step['op'] == 'seed') {
      out['count'] = seedLedger(
        ledger,
        probe,
        day: day,
        make: make,
        path: path,
      );
    } else {
      final result = harvest(ledger, probe, day: day, make: make);
      out['ids'] = [for (final entry in result.newCredits) entry.id];
      out['known'] = result.alreadyKnown;
      out['usable'] = result.usable;
      out['reason'] = result.reason;
      out['gained'] = result.gained;
      out['wrote'] = commitHarvest(ledger, result, path);
    }
  } finally {
    chmod('700', folder);
  }
  final file = File(path);
  out['file'] = file.existsSync() ? file.readAsStringSync() : null;
  return out;
}

void main() {
  test('seeds and harvests as Python does, byte for byte', () {
    catchLog();
    final offset = goldenNow.toLocal().timeZoneOffset.inMinutes;
    final rows = golden('harvest')
        .cast<Map<String, dynamic>>()
        .where((row) => row['offset'] == offset)
        .toList();
    expect(rows, isNotEmpty, reason: 'flutter_test_config.dart sets the zone');
    for (final row in rows) {
      final home = tempHome();
      put(home.data('other'), '');
      final steps = (row['steps'] as List).cast<Map<String, dynamic>>();
      final out = [for (final step in steps) run(home.ledger, step)];
      expect(out, row['out'], reason: '$steps');
    }
  });
}
