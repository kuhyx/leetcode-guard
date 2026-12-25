import 'dart:io';

import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/shape.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

void main() {
  test('shape messages and SQL statements', () {
    for (final row in golden('coach_shape').cast<Map<String, dynamic>>()) {
      if (row['statement'] case final String statement) {
        expect(isSql(statement), row['sql'], reason: statement);
        continue;
      }
      final text = row['text'] as String;
      final got = checkShape(text);
      expect(shapePrefix.hasMatch(text), row['prefix'], reason: text);
      expect([got.verdict, got.missing, got.via], row['check'], reason: text);
      expect(hints([...got.missing, 'nope']), row['hints'], reason: text);
    }
  });

  test('the notes kuhy reads', () {
    // The real toolbox, as the golden of `toolbox.dart` keeps it.
    final real = golden('coach_toolbox').first as Map<String, dynamic>;
    final path = '${tempHome().home}/toolbox.json';
    File(path).writeAsStringSync(real['file'] as String);
    final box = loadToolboxSafe(path);
    for (final row in golden('coach_gate_notes').cast<Map<String, dynamic>>()) {
      if (row['prop'] case final String prop) {
        expect(propertyLine(prop, box), row['line']);
      } else if (row['check'] case final List<dynamic> check) {
        final [verdict as String, missing as List, via as String] = check;
        final note = reqNote(
          Check(verdict, missing: missing.cast<String>(), via: via),
          1,
          forced: row['forced'] as bool,
          limit: 3,
          box: box,
        );
        expect(note, row['note'], reason: '$row');
      } else {
        expect(
          refusal(row['tries'] as int, 3, sql: row['sql'] as bool),
          row['refusal'],
        );
      }
    }
  });
}
