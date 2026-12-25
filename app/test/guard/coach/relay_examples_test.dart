import 'package:leetcode_guard/guard/coach/relay_examples.dart';
import 'package:test/test.dart';

import '../golden.dart';

void main() {
  final row = golden('coach_relay_examples').single as Map<String, dynamic>;

  test('names and examples are those of Python', () {
    catchLog();
    for (final want in (row['parsed'] as List).cast<Map<String, dynamic>>()) {
      final (name, found) = parseExamples(want['in'] as String);
      expect(
        {
          'in': want['in'],
          'name': name,
          'found': [
            for (final e in found)
              [e.n, dumpsPython(e.args), dumpsPython(e.expected)],
          ],
        },
        want,
        reason: '${want['in']}',
      );
    }
  });

  test('top-level splits', () {
    for (final [text, parts] in (row['splits'] as List).cast<List<dynamic>>()) {
      expect(splitTopLevel(text as String), parts, reason: text);
    }
  });
}
