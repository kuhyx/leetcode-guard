import 'dart:io';

import 'package:leetcode_guard/guard/coach/history.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

void main() {
  late GuardFiles files;
  late List<String> log;
  setUp(() {
    log = catchLog();
    files = tempHome();
  });

  (int, String, String) history(List<String> argv) {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = historyMain(argv, files: files, out: out, err: err);
    return (code, '$out', '$err');
  }

  (int, String, String) expected(Json row) =>
      (row['code']! as int, '${row['out']}', '${row['err']}');

  test('the submissions are summed up as Python does', () {
    final path = files.data('history/two-sum.json');
    for (final row in golden('coach_history').cast<Json>()) {
      if (row['argv'] case final List<Object?> argv) {
        final file = File(path);
        if (file.existsSync()) file.deleteSync();
        expect(history(argv.cast()), expected(row), reason: '$argv');
      } else {
        final file = File(path);
        if (file.existsSync()) file.deleteSync();
        if (row['text'] case final String text) put(path, text);
        expect(history(['two-sum']), expected(row), reason: '${row['text']}');
      }
    }
  });

  test('a mirror that is no file, or no text, is unreadable', () {
    final path = files.data('history/two-sum.json');
    Directory(path).createSync(recursive: true);
    const unreadable = 'The submission mirror for two-sum is unreadable.\n';
    expect(history(['two-sum']).$2, unreadable);
    Directory(path).deleteSync();
    File(path).writeAsBytesSync([0xff]);
    expect(history(['two-sum']).$2, unreadable);
    expect(log, hasLength(2));
  });

  test('every session file gets the row Python gives it', () {
    for (final row in golden('coach_report').cast<Json>()) {
      final logs = SessionLogs.read(tempHome(), const {}, DateTime.now);
      for (final entry in (row['files']! as Json).entries) {
        put('${logs.folder}/${entry.key}', '${entry.value}');
      }
      final out = StringBuffer();
      final code = reportMain(
        const [],
        logs: logs,
        out: out,
        err: StringBuffer(),
      );
      final home = logs.folder.split('/.local/').first;
      expect(
        (code, '$out'.replaceAll(home, 'HOME')),
        (row['code'], row['out']),
      );
    }
  });
}
