import 'dart:io';

import 'package:leetcode_guard/guard/twins.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('coverage files give the twins Python gets', () {
    catchLog();
    for (final row in golden('pool_twins').cast<Map<String, dynamic>>()) {
      final root = tempHome().home;
      (row['files'] as Map<String, dynamic>).forEach((subject, text) {
        if (text != null) {
          put('$root/subjects/$subject/coverage.json', text as String);
        }
      });
      final found = readTwins((row['subjects'] as List).cast(), root);
      expect(
        [
          for (final (:keep, :hold, :module) in found) [keep, hold, module],
        ],
        row['twins'],
        reason: '$row',
      );
    }
  });

  test('a folder in place of the file is warned about, a missing one not', () {
    final log = catchLog();
    final root = tempHome().home;
    expect(readTwins(['s'], root), isEmpty);
    expect(log, isEmpty);
    Directory('$root/subjects/s/coverage.json').createSync(recursive: true);
    expect(readTwins(['s'], root), isEmpty);
    expect(log.single, contains('no plain file'));
  });

  test('delayed checks are read as Python reads them', () {
    final log = catchLog();
    for (final row in golden('pool_checks').cast<Map<String, dynamic>>()) {
      final path = '${tempHome().home}/delayed_checks.json';
      if (row['file'] case final String text) put(path, text);
      final got = DelayedChecks.load(path);
      expect(
        got == null
            ? null
            : [got.unit, got.subject, got.module, got.slugs, got.gateCards],
        row['checks'],
        reason: '$row',
      );
    }
    expect(log, anyElement(endsWith('unit must be a non-empty string')));
    expect(DelayedChecks.parse(<Object>[]), isNull);
    expect(log.last, endsWith('not an object'));
  });
}
