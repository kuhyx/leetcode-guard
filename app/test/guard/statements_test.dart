import 'dart:io';

import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/statements.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

List<String> _told(Statement item) => [
  item.titleSlug,
  item.title,
  item.difficulty,
  item.content,
];

Statement _statement(Object? told) {
  final [slug, title, difficulty, content] = (told! as List).cast<String>();
  return Statement(
    titleSlug: slug,
    title: title,
    difficulty: difficulty,
    content: content,
  );
}

void main() {
  test('an answer is parsed as Python parses it', () {
    final log = catchLog();
    for (final row in golden('net_statement_parse')) {
      final expected = row as Map<String, dynamic>;
      log.clear();
      final item = parseStatement(expected['data']);
      expect(
        item == null ? null : _told(item),
        expected['statement'],
        reason: '${expected['data']}',
      );
      expect(log, expected['log']);
    }
  });

  test('fetching asks, counts and reports as Python does', () async {
    final log = catchLog();
    for (final row in golden('net_statement_fetch')) {
      final expected = row as Map<String, dynamic>;
      final answers = (expected['answers'] as List)
          .cast<Map<String, dynamic>>();
      final asked = <Object?>[];
      log.clear();
      final found = await fetchStatements(
        (query, variables) async {
          final answer = answers[asked.length];
          asked.add(variables['titleSlug']);
          return Answer(
            data: answer['data'] as Map<String, dynamic>?,
            errors: (answer['errors'] as List? ?? const []).cast<String>(),
            transportError: answer['transport'] as String?,
          );
        },
        [
          for (var n = 0; n < answers.length; n++)
            Problem(slug: 'p$n', difficulty: 'Easy', acceptance: 1),
        ],
      );
      expect(asked, expected['asked']);
      expect(found.statements.map(_told).toList(), expected['statements']);
      expect(found.attempted, expected['attempted']);
      expect(found.reason, expected['reason']);
      expect(found.complete, expected['complete']);
      expect(log, expected['log']);
    }
  });

  test('the cache file is the one Python writes', () {
    final path = tempHome().data('new/statements.json');
    for (final row in golden('net_statement_write')) {
      final expected = row as Map<String, dynamic>;
      final written = writeStatements(
        path,
        (expected['statements'] as List).map(_statement).toList(),
        fetchedAt: (expected['fetchedAt'] as num).toDouble(),
      );
      expect(written, expected['written']);
      expect(File(path).readAsStringSync(), expected['text']);
      expect(File(path).statSync().mode & 511, expected['mode']);
    }
  });

  test('the cache is read, damage and all, as Python reads it', () {
    catchLog();
    final path = tempHome().data('statements.json');
    for (final row in golden('net_statement_read')) {
      final file = (row as Map<String, dynamic>)['file'] as String?;
      if (File(path).existsSync()) File(path).deleteSync();
      if (file != null) put(path, file);
      expect(
        [
          for (final MapEntry(:key, :value) in readStatements(path).entries)
            [key, ..._told(value)],
        ],
        row['cached'],
        reason: file,
      );
    }
  });

  test('a cache that cannot be written is reported', () {
    final log = catchLog();
    final home = tempHome();
    put(home.data('taken'), 'a file, not a folder');
    final path = home.data('taken/statements.json');
    expect(writeStatements(path, const [], fetchedAt: 0), isFalse);
    expect(log.single, startsWith('could not write the statement cache to '));
  });
}
