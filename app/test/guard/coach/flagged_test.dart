import 'package:leetcode_guard/guard/coach/flagged.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

final List<Json> _rows = golden('coach_flagged').cast<Json>();

Iterable<Json> _of(String kind) => _rows.where((row) => row['kind'] == kind);

Matcher _couldNot(Object message) =>
    throwsA(isA<CouldNotCheck>().having((e) => '$e', 'message', message));

void main() {
  setUp(catchLog);

  test('a printed report is read as Python reads it', () {
    for (final row in _of('report')) {
      String print() => '${row['printed']}';
      if (row['error'] case final String error) {
        // The two languages word a JSON error differently.
        final same = error.contains('not JSON (')
            ? startsWith(error.split('(').first)
            : equals(error);
        expect(() => flaggedRows(print), _couldNot(same), reason: '$row');
      } else {
        expect(flaggedRows(print), row['rows']);
        expect(flaggedSlugs(print).toList()..sort(), row['slugs']);
      }
    }
  });

  test('a flagged solve makes the same line', () {
    for (final row in _of('line')) {
      expect(evidenceLine(row['row']! as Json), row['line']);
    }
  });

  test('a report that fails is not an empty one', () {
    expect(
      () => flaggedRows(() => throw const FormatException('broken')),
      _couldNot(startsWith('the guard report failed (')),
    );
  });

  test("the guard's own report over a home with nothing in it", () {
    final files = tempHome();
    expect(
      flaggedRows(guardReport(files, keyPath: '${files.home}/no')),
      isEmpty,
    );
  });
}
