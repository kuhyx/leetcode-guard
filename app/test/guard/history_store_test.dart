import 'dart:io';

import 'package:leetcode_guard/guard/history_queries.dart';
import 'package:leetcode_guard/guard/history_store.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

HistoryRow _row(Map<String, dynamic> one) => HistoryRow(
  submissionId: one['submission_id'] as String,
  status: one['status'] as String,
  lang: one['lang'] as String,
  at: one['at'] as int,
  runtime: one['runtime'] as String,
  memory: one['memory'] as String,
);

Detail? _detail(Object? raw) => switch (raw) {
  {'code': final String? code, 'failure': final Map<String, dynamic> found} =>
    Detail(code, Map<String, Object>.from(found)),
  _ => null,
};

void main() {
  test('mirrors are read, changed and written as Python does', () {
    catchLog();
    for (final row in golden('history_mirrors')) {
      final one = row as Map<String, dynamic>;
      final files = tempHome();
      final path = historyPath(files, 'two-sum');
      if (one['file'] case final String text) put(path, text);
      final mirror = loadMirror(files, 'two-sum');
      for (final raw in one['steps'] as List) {
        final step = raw as Map<String, dynamic>;
        if (step['step'] == 'merge') {
          mirror.merge([
            for (final got in step['rows'] as List)
              _row(got as Map<String, dynamic>),
          ]);
        } else if (step['step'] == 'detail') {
          mirror.setDetail(step['id'] as String, _detail(step['detail']));
        }
        saveMirror(files, mirror);
        final (held, failed) = mirror.withFailure();
        expect(
          [
            mirror.newest(),
            mirror.owed(),
            [held, failed],
            mirror.withCode(),
          ],
          step['state'],
          reason: '${one['file']} $step',
        );
        expect(File(path).readAsStringSync(), step['saved']);
      }
    }
  });

  test('only a real slug names a file', () {
    for (final row in golden('history_slugs')) {
      final one = row as Map<String, dynamic>;
      expect(
        validHistorySlug(one['slug'] as String),
        one['valid'],
        reason: '${one['slug']}',
      );
    }
  });
}
