import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/review_ledger.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

void main() {
  setUp(catchLog);

  test('the rows written are those of Python, to the byte', () {
    final at = DateTime.utc(2026, 12, 25, 23, 59, 59, 0, 250);
    for (final row in golden('coach_review_ledger').cast<Json>()) {
      final home = tempHome().home;
      final path = '$home/rl/deep/review_ledger.json';
      final ledger = ReviewLedger(path, keyPath: '$home/key');
      if (row['key'] case final String key) put('$home/key', key);
      if (row['disk'] case final String disk) put(path, disk);
      for (final step in (row['steps']! as List<Object?>).cast<Json>()) {
        bool? fresh;
        String? error;
        try {
          fresh = ledger.record(
            '${step['slug']}',
            '${step['cause']}',
            due: step['due']! as int,
            now: at,
          );
        } on LedgerError catch (caught) {
          error = '$caught'.replaceAll(home, 'HOME');
        }
        expect(fresh, step['fresh'], reason: '$row');
        // The two languages word a file error differently.
        final wanted = step['error'] as String?;
        if (wanted != null && wanted.contains('cannot read the signing key')) {
          expect(error, startsWith(wanted.split(': ').first));
        } else {
          expect(error, wanted, reason: '$row');
        }
        final file = File(path);
        expect(
          file.existsSync() ? file.readAsBytesSync() : null,
          switch (step['file']) {
            final String text => utf8.encode(text),
            _ => null,
          },
          reason: '$row',
        );
        if (step['mode'] case final int mode) {
          expect(file.statSync().mode & 0x1ff, mode);
        }
      }
    }
  });

  test('the usual place, the local time, and a disk that refuses', () {
    final files = tempHome();
    put('${files.home}/key', 'secret');
    final ledger = ReviewLedger.of(files, keyPath: '${files.home}/key');
    expect(
      ledger.path,
      '${files.home}/.local/share/leetcode-coach/review_ledger.json',
    );
    expect(ledger.record('a', 'c', due: 1), isTrue);
    final now = DateTime(2026, 12, 25, 12);
    expect(ledger.record('b', 'c', due: 1, now: now), isTrue);
    expect(File(ledger.path).readAsStringSync(), contains(isoLocal(now)));

    final blocked = ReviewLedger(
      '${files.home}/key/in/a/file.json',
      keyPath: '${files.home}/key',
    );
    expect(
      () => blocked.record('a', 'c', due: 1),
      throwsA(
        isA<LedgerError>().having(
          (e) => e.message,
          'message',
          startsWith('cannot write the review ledger at '),
        ),
      ),
    );
    Directory('${files.home}/folder.json').createSync();
    final folder = ReviewLedger(
      '${files.home}/folder.json',
      keyPath: '${files.home}/key',
    );
    expect(() => folder.record('a', 'c', due: 1), throwsA(isA<LedgerError>()));
  });
}
