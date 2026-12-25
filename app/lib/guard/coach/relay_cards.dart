/// Step 5's reward: the post-mortem's property cards, from the answer key
/// (`leetcode_coach/relay/cards.py`).
///
/// A card failure only fills `error`; the step stays passed.
library;

import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// `make_cards.DECK_NAME`.
const cardDeck = 'LeetCode';

/// `toolbox_cards.SLUG`.
const toolboxSlug = 'toolbox';

/// The card builder, checker and deliverer.
abstract interface class CardTools {
  /// `toolbox_cards.cards_for`. Its [Exception] must print as Python's
  /// message.
  List<Json> cardsFor(List<String> names);

  /// `card_rules.validate`: what is wrong, nothing when the cards are fine.
  List<String> validate(String slug, List<Json> cards);

  /// `make_cards.deliver`: the line that says where the cards went.
  Future<String> deliver(String slug, List<Json> cards);
}

String _message(Object error) =>
    error is FormatException ? error.message : '$error';

/// Builds and delivers the cards; `{built, deck, error}`.
Future<Json> buildCards(
  CardTools tools,
  Session session,
  List<String> entries, {
  bool dryRun = false,
}) async {
  Json out(int built, [String? error]) => {
    'built': built,
    'deck': cardDeck,
    'error': error,
  };
  final List<Json> cards;
  try {
    cards = tools.cardsFor([...entries]);
  } on Exception catch (error) {
    guardLog('no cards for ${session.slug}: ${_message(error)}');
    return out(0, 'no cards: ${_message(error)}');
  }
  final errors = tools.validate(toolboxSlug, cards);
  if (errors.isNotEmpty) {
    guardLog('cards rejected for ${session.slug}: $errors');
    return out(0, 'cards rejected: ${errors.join('; ')}');
  }
  if (dryRun) return out(cards.length);
  final String line;
  try {
    line = await tools.deliver(toolboxSlug, cards);
  } on Object catch (error) {
    // AnkiConnect, the package and the disk all fail in their own ways; none
    // of them may cost the passed step.
    guardLog('card delivery failed for ${session.slug}: ${_message(error)}');
    return out(0, 'delivery failed: ${_message(error)}');
  }
  guardLog('cards for ${session.slug}: $line');
  session.logEvent('postmortem', {'cards': cards.length});
  return out(cards.length);
}
