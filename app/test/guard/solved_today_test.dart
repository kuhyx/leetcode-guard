import 'dart:io';

import 'package:leetcode_guard/guard/solved_today.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('answers as Python does', () {
    catchLog();
    final offset = goldenNow.toLocal().timeZoneOffset.inMinutes;
    final rows = golden('solved_today')
        .cast<Map<String, dynamic>>()
        .where((row) => row['offset'] == offset)
        .toList();
    expect(rows, isNotEmpty, reason: 'flutter_test_config.dart sets the zone');
    for (final row in rows) {
      final home = tempHome();
      final path = home.ledger;
      final key = home.data('key');
      put(home.data('other'), '');
      if (row['key'] case final String secret) put(key, secret);
      final text = row['text'] as String?;
      if (text == 'DIRECTORY') {
        Directory(path).createSync();
      } else if (text != null) {
        put(path, text);
      }
      final answer = solvedToday(
        now: goldenNow,
        ledgerPath: path,
        keyPath: key,
      );
      final reason = answer.reason
          .replaceAll(path, 'LEDGER')
          .replaceAll(key, 'KEY');
      expect({
        'offset': offset,
        'text': text,
        'key': row['key'],
        'checked': answer.checked,
        'solved': answer.solved,
        'count': answer.count,
        'reason': reason.split(':').first,
        'settled': answer.settledByCredit,
      }, row);
    }
  });
}
