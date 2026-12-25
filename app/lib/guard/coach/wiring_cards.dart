/// The cards of a coach session: the toolbox's, their checks and their
/// delivery (`leetcode_coach/toolbox_cards.py`, `make_cards.py`).
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/coach/card_rules.dart';
import 'package:leetcode_guard/guard/coach/make_cards.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/relay_cards.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/coach/toolbox_cards.dart' as cards;
import 'package:leetcode_guard/guard/files.dart';

/// Step 5's cards: the toolbox at [toolbox] (asked at each use), the rules and
/// the builder.
class CoachCards implements CardTools {
  /// Cards delivered by [delivery].
  const new(this.toolbox, this.delivery);

  /// `toolboxFile`.
  final String Function() toolbox;

  /// The card builder.
  final CardDelivery delivery;

  @override
  List<Json> cardsFor(List<String> names) {
    try {
      return cards.cardsFor(names, path: toolbox(), load: loadToolboxJson);
    } on cards.UnknownEntry catch (error) {
      throw FormatException(pythonRepr(error.message));
    }
  }

  @override
  List<String> validate(String slug, List<Json> found) =>
      cardErrors(slug, found);

  @override
  Future<String> deliver(String slug, List<Json> found) =>
      delivery.deliver(slug, found);
}

/// The JSON object in the toolbox file (`toolbox.load`).
Json loadToolboxJson(String path) => switch (readJsonFile(path)) {
  final Json data => data,
  _ => throw FormatException('$path is not a JSON object'),
};

/// The `cards` command run inside this program, for a card block of the local
/// coach: [environment] names the session that hears of the delivery.
cards.CardBuilder cardBuilder({
  required CardDelivery delivery,
  required SessionLogs Function(Map<String, String> environment) logs,
  required Map<String, String> environment,
}) => (spec) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await makeCardsCommand(
    ['-'],
    delivery: delivery,
    appendCurrent: logs(environment).appendRunning,
    input: Stream.value(utf8.encode(spec)),
    out: out.writeln,
    err: err.writeln,
  );
  return (exitCode: code, output: '$out$err');
};
