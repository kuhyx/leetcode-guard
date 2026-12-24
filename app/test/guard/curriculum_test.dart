import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('reads a curriculum, and places each problem, as Python does', () {
    final log = catchLog();
    final path = '${tempHome().home}/curriculum.json';
    expect(Curriculum.load(path), isNull);
    expect(log, isEmpty);
    for (final row in golden('curriculum')) {
      final {'document': Object document, 'units': List<dynamic>? units} =
          row as Map<String, dynamic>;
      put(path, document);
      final read = Curriculum.load(path);
      expect(
        read?.units.map(
          (unit) => [
            unit.id,
            unit.tags.toList()..sort(),
            unit.subject,
            unit.modules,
          ],
        ),
        units,
        reason: '$document',
      );
      if (read == null) {
        expect(log.removeLast(), startsWith('curriculum refused'));
        continue;
      }
      for (final pair in row['topics'] as List) {
        final [topics as List, index] = pair as List;
        expect(read.unitIndex(topics.cast()), index, reason: '$topics');
      }
    }
    expect(log, isEmpty);
  });

  test('a problem of a block not taught yet comes after the others', () {
    const blocks = Blocks(
      Curriculum([
        Unit(id: 'arrays', tags: {'array'}),
        Unit(id: 'stacks', tags: {'stack'}),
        Unit(id: 'graphs', tags: {'graph'}),
      ]),
      [Theory.pending, Theory.done, Theory.unknown],
    );
    expect(blocks.key(['array']), (1, 0));
    expect(blocks.key(['stack']), (0, 1));
    expect(blocks.key(['graph']), (1, 2));
    expect(blocks.key(['new']), (0, 3));
    expect(blocks.unitId(['graph']), 'graphs');
    expect(blocks.unitId(['new']), '');
  });
}
