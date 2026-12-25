import 'dart:io';

import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

List<List<Object>> _pairs(Map<String, int> counts) => [
  for (final MapEntry(:key, :value) in counts.entries) [key, value],
];

Map<String, Object>? _shown(Progress? found) => found == null
    ? null
    : {
        'solved': _pairs(found.solved),
        'total': _pairs(found.total),
        'fetchedAt': found.fetchedAt,
        'solvedAll': found.solvedAll,
        'totalAll': found.totalAll,
        'remaining': difficulties.map(found.remaining).toList(),
      };

void main() {
  test('an answer is parsed as Python parses it', () {
    for (final row in golden('net_progress_parse')) {
      final expected = row as Map<String, dynamic>;
      expect(
        _shown(parseProgress(expected['data'], fetchedAt: 12.5)),
        expected['progress'],
        reason: '${expected['data']}',
      );
    }
  });

  test('the cache is read, damage and all, as Python reads it', () {
    catchLog();
    final path = tempHome().data('progress.json');
    for (final row in golden('net_progress_read')) {
      final file = (row as Map<String, dynamic>)['file'] as String?;
      if (File(path).existsSync()) File(path).deleteSync();
      if (file != null) put(path, file);
      expect(_shown(readProgressCache(path)), row['progress'], reason: file);
    }
  });

  test('refreshing asks, writes and falls back as Python does', () async {
    final log = catchLog();
    final path = tempHome().data('new/progress.json');
    for (final row in golden('net_progress_refresh')) {
      final expected = row as Map<String, dynamic>;
      final answer = expected['answer'] as Map<String, dynamic>;
      final asked = <Object?>[];
      log.clear();
      final found = await refreshProgress(
        (query, variables) async {
          asked.add(variables);
          return Answer(
            data: answer['data'] as Map<String, dynamic>?,
            errors: (answer['errors'] as List? ?? const []).cast<String>(),
            transportError: answer['transport'] as String?,
          );
        },
        'kuhy',
        path,
        now: 7.5,
      );
      expect(asked, expected['asked']);
      expect(_shown(found), expected['progress']);
      final file = File(path);
      expect(
        file.existsSync() ? file.readAsStringSync() : null,
        expected['file'],
      );
      // An unreadable cache never comes up here, so the lines are the same.
      expect(log, expected['log']);
    }
  });

  test('a cache that cannot be written is reported', () {
    final log = catchLog();
    final home = tempHome();
    put(home.data('taken'), 'a file, not a folder');
    final written = writeProgressCache(
      home.data('taken/progress.json'),
      const Progress(solved: {}, total: {}, fetchedAt: 0),
    );
    expect(written, isFalse);
    expect(log.single, startsWith('could not write progress cache to '));
  });
}
