import 'package:leetcode_guard/guard/coach/gate_detector.dart';
import 'package:test/test.dart';

import '../golden.dart';

void main() {
  test('transcripts and replies are judged as Python judges them', () {
    final log = catchLog();
    for (final row in golden(
      'coach_gate_detector',
    ).cast<Map<String, dynamic>>()) {
      final turns = transcriptLines(row['raw'] as String);
      final reason = row['raw'] as String;
      expect(turns.length, row['entries'], reason: reason);
      expect([for (final t in turns) textOf(t)], row['text']);
      expect([for (final t in turns) kuhyText(t)], row['kuhy']);
      final identifiers = starterIdentifiers(turns);
      expect(identifiers.toList()..sort(), row['idents'], reason: reason);
      final allowed = allowedText(turns);
      expect(allowed, row['allowed'], reason: reason);
      for (final asked in row['replies'] as List<dynamic>) {
        final [reply as String, want as List<dynamic>] = asked as List<dynamic>;
        expect(
          offendingSnippets(reply, identifiers, allowed),
          want,
          reason: '$reply / ${row['idents']}',
        );
      }
    }
    expect(log, isNotEmpty);
  });

  test('a turn of the wrong shape has no text', () {
    expect(textOf({'message': 3}), '');
    expect(kuhyText({'type': 'user'}), '');
    expect(
      textOf({
        'message': <String, Object?>{'content': null},
      }),
      '',
    );
  });
}
