import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/review_cli.dart';
import 'package:leetcode_guard/guard/coach/review_ledger.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

final _now = DateTime(2026, 12, 25, 12);
final _stamp = RegExp('"ts": "20[^"]*"');

Map<String, String> _sessions(String folder) {
  if (!Directory(folder).existsSync()) return {};
  return {
    for (final file in Directory(folder).listSync().whereType<File>())
      file.uri.pathSegments.last.replaceFirst(Day.local(_now).key, 'TODAY'):
          file.readAsStringSync().replaceAll(_stamp, '"ts": "TS"'),
  };
}

ReviewCli _cli(
  String home,
  StringSink out,
  StringSink err,
  List<int> sheet, {
  String printed = '{"flagged": []}',
  String? cluster,
}) => ReviewCli(
  report: () => printed,
  ledger: ReviewLedger('$home/review_ledger.json', keyPath: '$home/key'),
  logs: SessionLogs('$home/sessions', clock: () => _now, cluster: cluster),
  skeletons: '$home/skeletons',
  out: out,
  err: err,
  sheetOut: sheet.addAll,
);

void main() {
  setUp(catchLog);

  test('the commands answer and write as Python does', () {
    for (final row in golden('coach_review_cli').cast<Json>()) {
      final top = tempHome().home;
      final home = '$top/cli';
      for (final MapEntry(:key, :value) in (row['files']! as Json).entries) {
        put('$home/$key', value! as String);
      }
      for (final run in (row['runs']! as List<Object?>).cast<Json>()) {
        final out = StringBuffer();
        final err = StringBuffer();
        final sheet = <int>[];
        final code = _cli(
          home,
          out,
          err,
          sheet,
          printed: row['printed']! as String,
          cluster: row['cluster'] as String?,
        ).main((run['argv']! as List<Object?>).cast<String>());
        final reason = '${run['argv']}';
        String scrub(Object text) => '$text'.replaceAll(top, 'HOME');
        expect(code, run['code'], reason: reason);
        expect(
          '${utf8.decode(sheet)}${scrub(out)}',
          run['out'],
          reason: reason,
        );
        expect(scrub(err), run['err'], reason: reason);
        expect(_sessions('$home/sessions'), run['after'], reason: reason);
      }
      expect(File('$home/review_ledger.json').existsSync(), row['ledger']);
    }
  });

  test('an event that cannot be written leaves the ledger row', () {
    final home = tempHome().home;
    put('$home/key', 'secret');
    put('$home/sessions', 'a file, not a folder');
    final out = StringBuffer();
    final code = _cli(
      home,
      out,
      StringBuffer(),
      [],
      printed: '{"flagged": [{"slug": "two-sum"}]}',
    ).main(['review-finish', 'two-sum', '--cause', 'debugging']);
    expect(code, 3);
    expect('$out', startsWith('ledger row written, review event NOT logged ('));
    expect(File('$home/review_ledger.json').existsSync(), isTrue);
  });
}
