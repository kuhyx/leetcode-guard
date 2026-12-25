import 'dart:io';

import 'package:leetcode_guard/guard/coach/relay_done.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

void main() {
  const now = 10000000000;

  test('the file is loaded, compacted and appended to as Python does', () {
    catchLog();
    for (final row in golden('coach_relay_done').cast<Map<String, dynamic>>()) {
      final path = '${tempHome().home}/sub/requests_done.jsonl';
      final file = File(path);
      if (row['in'] case final String text) put(path, text);
      DoneMap(path, () => now);
      final after = file.existsSync() ? file.readAsStringSync() : null;
      expect(after, row['after'], reason: '${row['in']}');
      DoneMap(
        path,
        () => now,
      ).put('new', 'desktop', {'ok': false, 'error': 'é "q"'});
      expect(file.readAsStringSync(), row['put'], reason: '${row['in']}');
    }
  });

  test('a new file is private; results expire and survive a restart', () {
    var time = now;
    final path = '${tempHome().home}/sub/done';
    final map = DoneMap(path, () => time)
      ..put('d', 'desktop', {'n': 1})
      ..put('p', 'phone', {'n': 2});
    expect(File(path).statSync().modeString(), 'rw-------');
    final again = DoneMap(path, () => time);
    expect(again.get('p')!.result, {'n': 2});
    expect(again.get('p')!.rid, 'p');
    time += desktopKeepMs + 1;
    expect(map.get('d'), isNull);
    expect(map.get('p'), isNotNull);
    time = now + keepMs + 1;
    expect(map.get('p'), isNull);
    expect(map.get('none'), isNull);
    // The compaction goes through `<stem>.tmp`, also without a suffix.
    DoneMap(path, () => time);
    expect(File(path).readAsStringSync(), '');
  });
}
