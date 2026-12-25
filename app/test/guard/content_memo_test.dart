import 'dart:io';

import 'package:leetcode_guard/guard/content_memo.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('digests and their failures match Python', () {
    final log = catchLog();
    final path = tempHome().data('file');
    for (final row in golden('net_digests')) {
      final content = (row as Map<String, dynamic>)['content'] as String?;
      if (File(path).existsSync()) File(path).deleteSync();
      if (content != null) put(path, content);
      log.clear();
      expect(fileDigest(path), row['file']);
      expect(keyDigest(path), row['key']);
      expect([
        for (final line in log) line.replaceAll(path, 'PATH'),
      ], row['log']);
    }
  });

  test('the memo keeps and drops what Python keeps and drops', () {
    final memo = ContentMemo<int>();
    for (final row in golden('net_memo')) {
      final {'step': String step, 'key': int key, 'value': int value} =
          row as Map<String, dynamic>;
      if (step == 'put') memo.put(('k', key), value);
      if (step == 'clear') memo.clear();
      expect([for (var n = 0; n < 10; n++) memo.get(('k', n))], row['held']);
    }
  });
}
