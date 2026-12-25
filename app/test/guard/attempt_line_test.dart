import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/attempt_line.dart';
import 'package:leetcode_guard/guard/attempt_slugs.dart';
import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('says and writes what Python does', () async {
    for (final row in golden('histc_line').cast<Map<String, Object?>>()) {
      catchLog();
      final files = tempHome();
      final paths = {
        'ledger': files.ledger,
        'pool': files.pool,
        'curriculum': files.config('curriculum.json'),
        'cards': '${files.tutor}/subjects/algo/cards.json',
        'log': '${files.tutor}/log.jsonl',
        'attempts': files.data('attempts.json'),
      };
      for (final MapEntry(key: name, value: path) in paths.entries) {
        if (row[name] case final String text) put(path, text);
      }
      final rows = row['rows'] as List<Object?>?;
      final said = await attemptsLine(
        files,
        key: goldenKey,
        now: DateTime.fromMillisecondsSinceEpoch((row['now']! as int) * 1000),
        fetch: () async => rows == null
            ? null
            : [
                for (final found in rows.cast<List<Object?>>())
                  (
                    id: found[0]! as String,
                    slug: found[1]! as String,
                    status: found[2]! as String,
                    at: found[3]! as int,
                  ),
              ],
        curriculum: Curriculum.load(paths['curriculum']!),
      );
      final after = File(paths['attempts']!);
      final reason = jsonEncode(row);
      expect(said, row['said'], reason: reason);
      expect(
        after.existsSync() ? after.readAsStringSync() : null,
        row['after'],
        reason: reason,
      );
    }
  });

  test('knows the slugs Python does', () {
    catchLog();
    for (final row in golden('histc_slugs').cast<Map<String, Object?>>()) {
      final files = tempHome();
      if (row['file'] case final String text) put(files.pool, text);
      final found = SlugIndex(files.pool).current();
      expect(
        found == null ? null : (found.toList()..sort()),
        row['slugs'],
        reason: '${row['file']}',
      );
    }
  });

  test('reads a changed pool again and warns once per outage', () {
    final log = catchLog();
    final files = tempHome();
    final index = SlugIndex(files.pool);
    expect(index.current(), isNull);
    expect(index.current(), isNull);
    expect(log, hasLength(1));
    String pool(String slug) => jsonEncode({
      'version': 1,
      'fetched_at': 1,
      'problems': [
        {'titleSlug': slug, 'difficulty': 'Easy', 'acRate': 1},
      ],
    });
    put(files.pool, pool('a'));
    expect(index.current(), {'a'});
    expect(index.current(), {'a'});
    put(files.pool, pool('bb'));
    expect(index.current(), {'bb'});
    put(files.pool, 'broken');
    log.clear();
    expect(index.current(), isNull);
    expect(index.current(), isNull);
    expect(log.where((l) => l.contains('heartbeats')), hasLength(1));
  });
}
