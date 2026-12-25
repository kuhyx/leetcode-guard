import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/strip_text.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('the strip says what Python says in every state', () {
    for (final row in golden('strip_text').cast<Json>()) {
      final text = StripText(
        needed: row['needed']! as int,
        earned: row['earned'] as int?,
        verifying: row['verifying']! as bool,
        fastPathDown: row['down']! as bool,
      );
      expect(
        [text.title, text.headline, text.paid, text.filled, text.hollow],
        [
          for (final key in ['title', 'headline', 'paid', 'filled', 'hollow'])
            row[key],
        ],
        reason: '$row',
      );
      expect(text.extraTab, isFalse);
    }
  });
}
