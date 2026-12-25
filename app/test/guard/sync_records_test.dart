import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/sync_records.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  final rows = golden('syncb_records').cast<Map<String, dynamic>>();
  List<Map<String, dynamic>> having(String key) =>
      rows.where((row) => row.containsKey(key)).toList();

  test('the token is read as Python reads it', () {
    catchLog();
    final home = tempHome();
    final path = '${home.home}/token';
    expect(readSyncToken(path), isNull);
    for (final row in having('token')) {
      final bytes = base64Decode(row['token'] as String);
      File(path).writeAsBytesSync(bytes);
      if (row.containsKey('error')) {
        expect(() => readSyncToken(path), throwsFormatException);
      } else {
        expect(readSyncToken(path), row['ok'], reason: '$bytes');
      }
    }
  });

  test('an unreadable token is no token, and only the path is logged', () {
    final lines = catchLog();
    final home = tempHome();
    expect(readSyncToken(home.home), isNull);
    expect(lines.single, contains(home.home));
  });

  test('entry times are stamped as Python stamps them', () {
    catchLog();
    for (final row in having('time')) {
      final entries = entriesFromRecords(
        decodeLog(
          jsonEncode({
            'ac:1': {
              'id': 'ac:1',
              'fields': {
                'entry': [
                  {
                    'entry_id': 'ac:1',
                    'kind': 'credit',
                    'day': '2026-12-20',
                    'created_at': row['time'],
                    'amount': 1,
                    'device': 'pc',
                    'detail': <String, Object?>{},
                  },
                  '2026-12-20T10:11:12.345Z-0000-pc',
                ],
              },
              'deleted': false,
              'deleted_hlc': null,
            },
          }),
        ),
      );
      final ledger = Ledger(keyReadable: true)
        ..entries['ac:1'] = entries.single;
      final stamp = recordsFromLedger(ledger)['ac:1']!.fields['entry']!.$2;
      expect(stamp.toStr(), row['stamp'], reason: row['time'] as String);
    }
  });

  test('a device file is read, skipped or refused as in Python', () {
    catchLog();
    for (final row in having('peer')) {
      final text = row['peer'] as String;
      final reason = text;
      switch (row['error']) {
        case 'skip':
          expect(() => decodeLog(text), throwsFormatException, reason: reason);
        case 'raise':
          expect(() => decodeLog(text), throwsStateError, reason: reason);
        default:
          final ok = row['ok'] as Map<String, dynamic>;
          final log = decodeLog(text);
          expect(encodeLog(log), ok['log'], reason: reason);
          expect(
            [for (final entry in entriesFromRecords(log)) entry.id],
            ok['ids'],
            reason: reason,
          );
      }
    }
  });

  test('a merge leaves the same ledger bytes as Python', () {
    catchLog();
    final home = tempHome();
    final path = '${home.home}/ledger.json';
    for (final row in having('ledger')) {
      put(path, row['ledger'] as String);
      final ledger = Ledger.load(path, goldenKey);
      var merged = recordsFromLedger(pushable(ledger));
      for (final peer in (row['peers'] as List).cast<String>()) {
        merged = mergeLogs(merged, decodeLog(peer));
      }
      final taken = take(ledger, entriesFromRecords(merged), goldenKey);
      ledger.save(path);
      expect(encodeLog(merged), row['log']);
      expect(taken, row['taken']);
      expect(File(path).readAsStringSync(), row['saved']);
    }
  });

  test('a time without an offset is local', () {
    expect(
      parseIso('2026-12-20T10:11:12.5'),
      DateTime(2026, 12, 20, 10, 11, 12, 500),
    );
  });
}
