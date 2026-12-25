/// The shape that every card of a post-mortem must have
/// (`leetcode_coach/card_rules.py`).
///
/// Short on purpose: a card that breaks a rule is named, so that the model
/// shortens it instead of shipping a paragraph. A yes/no or either/or
/// question is a coin flip, and two questions on one front split the recall.
library;

import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// The most words on a front.
const frontMaxWords = 20;

/// The most words on a back.
const backMaxWords = 8;

/// The fewest and the most cards of one post-mortem.
const (int, int) cardCount = (1, 6);

/// One card: its `front` and its `back`.
typedef Card = Map<String, String>;

final _yesNo = RegExp(
  '^(?:is|are|does|do|did|can|could|should|will|would|has|have|was|were)'
  '(?!$pythonWord)',
  caseSensitive: false,
  unicode: true,
);
final _eitherOr = RegExp(
  '(?<!$pythonWord)or(?!$pythonWord)',
  caseSensitive: false,
  unicode: true,
);

/// `{ ... }` with either kind of dots, or the one-character dots anywhere.
final _placeholder = RegExp('\\{$pythonSpace*\\.\\.\\.$pythonSpace*\\}|…');
final _clause = RegExp('[:—]|\\.$pythonSpace');

String _field(Json card, String name) => pythonStrip('${card[name] ?? ''}');

/// What is wrong with the shape of card [number]: a pass on a coin flip or a
/// placeholder proves no recall.
List<String> shapeErrors(int number, String front, String back) {
  final question = foldedI(pythonStrip(front.split(_clause).last));
  final asks = question.endsWith('?');
  return [
    if ('?'.allMatches(front).length > 1)
      'card $number: two questions on one front; split it',
    if (asks && _yesNo.hasMatch(question))
      'card $number: yes/no front; ask for the thing itself'
    else if (asks && _eitherOr.hasMatch(question))
      'card $number: either/or front; the back is a coin flip',
    if (_placeholder.hasMatch(back))
      'card $number: placeholder in back; write the real code',
  ];
}

/// One line for each rule that [cards] break; empty when they are good
/// (`validate`).
List<String> cardErrors(String slug, List<Json> cards) {
  final (fewest, most) = cardCount;
  return [
    if (cards.length < fewest || cards.length > most)
      '${cards.length} cards; want $fewest-$most',
    for (final (index, card) in cards.indexed)
      ..._oneCard(index + 1, _field(card, 'front'), _field(card, 'back')),
    if (slug.isEmpty) 'missing slug',
  ];
}

List<String> _oneCard(int number, String front, String back) {
  if (front.isEmpty || back.isEmpty) {
    return ['card $number: empty front or back'];
  }
  final asked = pythonWords(front).length;
  final answered = pythonWords(back).length;
  return [
    if (front.contains('\n') || back.contains('\n'))
      'card $number: newlines are not allowed',
    if (asked > frontMaxWords)
      'card $number: front is $asked words (max $frontMaxWords)',
    if (answered > backMaxWords) _longBack(number, answered, back),
    ...shapeErrors(number, front, back),
  ];
}

String _longBack(int number, int words, String back) =>
    'card $number: back is $words words (max $backMaxWords): '
    '${pythonRepr(back)}';

/// [cards] as a Markdown table, so that the model passes them on instead of
/// typing them again.
String cardTable(List<Json> cards) {
  // A bare pipe would cut its cell in two.
  String cell(Json card, String name) =>
      _field(card, name).replaceAll('|', r'\|');
  return [
    '| Front | Back |',
    '|---|---|',
    for (final card in cards)
      '| ${cell(card, 'front')} | ${cell(card, 'back')} |',
  ].join('\n');
}

/// [cards] as Anki wants them: its fields are HTML, quotes stay.
List<Card> escapedCards(List<Json> cards) {
  String escaped(Json card, String name) => _field(
    card,
    name,
  ).replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  return [
    for (final card in cards)
      {'front': escaped(card, 'front'), 'back': escaped(card, 'back')},
  ];
}
