import 'package:leetcode_guard/guard/evening.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  final noon = DateTime(2026, 12, 24, 12);
  List<Map<String, dynamic>> rows(String name) =>
      golden(name).cast<Map<String, dynamic>>();

  test('decides what is paid as Python does', () {
    catchLog();
    for (final row in rows('error_evening')) {
      final home = tempHome().home;
      final ledger = row['ledger'] as String?;
      final key = row['key'] as String?;
      if (ledger != null) put('$home/ledger.json', ledger);
      if (key != null) put('$home/key', key);
      expect(
        eveningPaid('$home/ledger.json', keyFile: '$home/key', now: noon),
        row['paid'],
        reason: '$row',
      );
    }
  });

  test('ends with the codes and words of Python', () async {
    catchLog();
    final all = rows('error_evening');
    for (final row in rows('error_evening_exits')) {
      final paid = row['paid'] as bool;
      final home = tempHome().home;
      put('$home/key', 'secret');
      // The first ledger is a paid one, the last is missing.
      if (paid) put('$home/l', all.first['ledger'] as String);
      var out = StringBuffer();
      var err = StringBuffer();
      final waited = <Duration?>[];
      final early = await eveningPreflight(
        '$home/l',
        keyFile: '$home/key',
        now: noon,
        out: out,
        err: err,
        waitForX: (timeout) async {
          waited.add(timeout);
          return row['x'] as bool;
        },
      );
      expect([early, '$out', '$err'], row['evening_preflight']);
      expect(waited, paid ? isEmpty : [xWaitTimeout]);
      out = StringBuffer();
      err = StringBuffer();
      final busy = busyExit(
        '$home/l',
        keyFile: '$home/key',
        now: noon,
        err: err,
      );
      expect([busy, '$out', '$err'], row['busy_exit']);
    }
  });

  test('keeps the constants of Python', () {
    final row = rows('error_evening_constants').single;
    expect(
      [xWaitTimeout.inSeconds, exitNoX, exitEndEvening, eveningStopCommand],
      [row['wait'], row['noX'], row['end'], row['stop']],
    );
  });
}
