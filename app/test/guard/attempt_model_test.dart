import 'dart:convert';

import 'package:leetcode_guard/guard/attempt_model.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('files, days and pruning are as in Python', () {
    catchLog();
    for (final row in golden('attempt_model').cast<Map<String, Object?>>()) {
      switch (row) {
        case {'raw': final String raw, 'out': final String? out}:
          final read = parseAttempts(jsonDecode(raw));
          expect(
            read == null ? null : plainJson(attemptsDocument(read)),
            out,
            reason: raw,
          );
        case {'seconds': final int seconds, 'day': final String? day}:
          if (day == null) {
            expect(() => dayOf(seconds), throwsArgumentError);
          } else {
            expect(dayOf(seconds), day);
          }
        case {
          'today': final String today,
          'floor': final String floor,
          'kept': final List<Object?> kept,
        }:
          final now = Day.parse(today)!;
          expect(attemptCutoff(now), floor);
          final records = {
            for (final day in [Day.parse(floor)!.plus(-1).key, floor, today])
              day: AttemptRecord(day, 's'),
          };
          pruneAttempts(records, now);
          expect(records.keys.toList(), kept);
        default:
          fail('unknown row $row');
      }
    }
  });

  test('a dropped record and a bad file are named in the log', () {
    final log = catchLog();
    parseAttempts({
      'version': 1,
      'records': {'x': 1},
    });
    parseAttempts(null);
    parseAttempts({'version': 1});
    expect(log, [
      'attempts.json record x is malformed; dropped',
      'attempts.json has an unexpected shape or version',
      'attempts.json has no records object',
    ]);
  });
}
