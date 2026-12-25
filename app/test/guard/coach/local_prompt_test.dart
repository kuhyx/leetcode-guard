import 'package:leetcode_guard/guard/coach/local_prompt.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';

void main() {
  test('says and reads what Python does', () {
    for (final row in golden('coach_local_prompt').cast<Json>()) {
      String text(String name) => row[name]! as String;
      final got = switch (row['kind']) {
        'texts' => [
          withheldReply,
          coachReminder,
          localNotes,
          gateReasonCode('`a {x}`; b'),
          gateReasonLeak('hash map, stack'),
          gateReasonShape,
        ],
        'system' => systemPrompt(
          text('skill'),
          text('statement'),
          text('appendix'),
        ),
        'one' => endsWithOneTask(text('text')),
        _ => switch (splitRung(text('text'))) {
          (final rest, final rung) => [rest, rung],
        },
      };
      expect(got, row['out'], reason: '$row');
    }
  });

  test('a last paragraph of marks only ends on no task', () {
    // Python raises IndexError here.
    expect(endsWithOneTask('Why?\n\n***'), isFalse);
  });

  test('the appendix may be left out, open front matter is refused', () {
    expect(systemPrompt('a', 'b'), 'a\n${localNotes}b\n');
    expect(() => systemPrompt('---\nx', 'b'), throwsFormatException);
  });
}
