import 'dart:convert';

import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:test/test.dart';

import '../golden.dart';

void main() {
  test('a request is checked as Python checks it', () {
    for (final row in golden(
      'coach_relay_protocol',
    ).cast<Map<String, dynamic>>()) {
      final raw = row['raw'] as Object?;
      Object? seen;
      try {
        final r = parseRequest(raw, 'phone');
        seen = {
          'ok': [r.rid, r.kind, r.dev, r.body, r.transport],
        };
      } on BadRidError catch (error) {
        seen = {'bad_rid': '$error'};
      } on BadRequestError catch (error) {
        seen = {'bad': '$error'};
      }
      final want = <String, Object?>{...row}..remove('raw');
      if (want['ok'] case final List<dynamic> ok) {
        ok[3] = jsonDecode(ok[3] as String);
      }
      expect(seen, want, reason: jsonEncode(raw));
    }
  });

  test('results', () {
    expect([
      okResult({'a': 1}, at: 5, stateRev: 2),
      failureResult('x', 'y', at: 1),
      failureResult(
        'rate_limited',
        'y',
        at: 1,
        retry: true,
        extra: {'retry_after_ms': 3000},
      ),
      ['rate_limited', 'model_error', 'x'].map(okRetryable).toList(),
    ], golden('coach_relay_results'));
  });
}
