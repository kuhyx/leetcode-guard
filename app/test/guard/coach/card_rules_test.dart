import 'package:leetcode_guard/guard/coach/card_rules.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';

void main() {
  test('judges and writes cards as Python does', () {
    for (final row in golden('coach_card_rules').cast<Json>()) {
      final cards = (row['cards']! as List).cast<Json>();
      expect(
        cardErrors(row['slug']! as String, cards),
        row['errors'],
        reason: '$row',
      );
      if (row['table'] case final String table) {
        expect(cardTable(cards), table, reason: '$row');
        expect(escapedCards(cards), row['escaped'], reason: '$row');
      }
    }
  });

  test('a null field counts as empty', () {
    expect(
      cardErrors('s', [
        {'front': null, 'back': 'x'},
      ]),
      ['card 1: empty front or back'],
    );
  });
}
