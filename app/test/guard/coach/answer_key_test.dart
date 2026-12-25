import 'dart:io';

import 'package:leetcode_guard/guard/coach/answer_key.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

void main() {
  test('the answer key is read as Python reads it', () {
    final path = '${tempHome().home}/answer_key.json';
    for (final row in golden('coach_answer_key')) {
      final want = row as Map<String, dynamic>;
      File(path).writeAsStringSync(want['file'] as String);
      if (want['answers'] == null) {
        expect(
          () => loadAnswers(path),
          throwsFormatException,
          reason: '${want['file']}',
        );
        continue;
      }
      expect([
        for (final MapEntry(key: slug, value: a) in loadAnswers(path).entries)
          [
            slug,
            a.designRule,
            a.entries,
            a.alsoAccepted,
            a.keyRequirements,
            a.postmortemPoints,
          ],
      ], want['answers']);
    }
  });
}
