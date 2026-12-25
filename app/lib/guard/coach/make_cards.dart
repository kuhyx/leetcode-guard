/// Turns the cards of a post-mortem into Anki notes
/// (`leetcode_coach/make_cards.py`).
///
/// With Anki open they go straight into its collection, and Anki is asked to
/// sync so that the phone gets them. Otherwise they become a deck file to
/// import. Either way `cards.tsv` keeps them as plain text.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/anki_collection.dart';
import 'package:leetcode_guard/guard/coach/anki_connect.dart';
import 'package:leetcode_guard/guard/coach/anki_package.dart';
import 'package:leetcode_guard/guard/coach/html_unescape.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// The rules of `card_rules.py`. A card is `{"front": .., "back": ..}`.
typedef CardRules = ({
  List<String> Function(String slug, List<Json> cards) validate,
  String Function(List<Json> cards) table,
  List<Json> Function(List<Json> cards) escaped,
});

/// Appends an event to the running session's log, if there is a session
/// (`session_log.append_current`).
typedef AppendCurrent = void Function(String event, Json fields);

/// The folder under [home] that keeps the history and the deck files.
String cardsFolder(String home) => '$home/data/learn/leetcode';

/// [text], or a [FormatException] when it holds half a character: that cannot
/// be written, and a stand-in would give the note another id.
String _writable(String text) {
  if (text.runes.any((rune) => rune >= 0xd800 && rune <= 0xdfff)) {
    throw FormatException('half a character in a card', text);
  }
  return text;
}

final _unsafe = RegExp(r'[^\w@%+=:,./-]');

/// [text] as one word of a shell command (`shlex.quote`).
String shellWord(String text) => switch (text) {
  '' => "''",
  _ when _unsafe.hasMatch(text) => "'${text.replaceAll("'", "'\"'\"'")}'",
  _ => text,
};

/// Delivers checked cards.
class CardDelivery {
  /// Keeps its files in [folder] (see [cardsFolder]).
  const new({
    required this.folder,
    required this.anki,
    required this.rules,
    this.run = runProgram,
    this.now = DateTime.now,
  });

  /// The folder of the history and the deck files.
  final String folder;

  /// The running Anki, if it runs.
  final AnkiConnect anki;

  /// How cards are checked, shown and escaped.
  final CardRules rules;

  /// Runs the programs that make a deck file.
  final ProgramRunner run;

  /// The clock.
  final DateTime Function() now;

  void _log(String slug, List<Json> cards, String today) {
    final rows = StringBuffer();
    for (final card in cards) {
      final {'front': front as String, 'back': back as String} = card;
      rows.writeln(
        [today, slug, pythonStrip(front), pythonStrip(back)].join('\t'),
      );
    }
    final text = _writable('$rows');
    Directory(folder).createSync(recursive: true);
    File('$folder/cards.tsv').writeAsStringSync(text, mode: FileMode.append);
  }

  /// Puts [cards] into the open collection and asks for a sync; says what
  /// changed. With [replace] they become the whole card set of [slug].
  Future<String> pushDirect(
    String slug,
    List<Json> cards, {
    required bool replace,
  }) async {
    await anki.ensureModel(
      name: modelName,
      fields: modelFields,
      qfmt: modelFront,
      afmt: modelBack,
      css: modelStyle,
    );
    final (:added, :updated, :deleted) = await anki.syncNotes(
      deckName,
      modelName,
      slug,
      rules.escaped(cards),
      replace: replace,
    );
    await anki.sync();
    return "$added added, $updated updated, $deleted deleted in '$deckName'; "
        "AnkiWeb sync requested (lands on the phone at AnkiDroid's next sync)";
  }

  /// Writes the deck file of [today], which `anki <file>` imports; its path.
  Future<String> buildPackage(
    String slug,
    List<Json> cards,
    String today,
  ) async {
    final path = '$folder/anki/$today-$slug.apkg';
    Directory('$folder/anki').createSync(recursive: true);
    final notes = [
      for (final {'front': front as String, 'back': back as String}
          in rules.escaped(cards))
        (guid: noteGuid(slug, htmlUnescape(front)), front: front, back: back),
    ];
    await writeDeckFile(path, slug, notes, now: now(), run: run);
    return path;
  }

  /// Logs the checked [cards] and delivers them; the line that says how.
  /// [online] is whether Anki is open, when that is already known.
  Future<String> deliver(
    String slug,
    List<Json> cards, {
    bool replace = false,
    bool? online,
  }) async {
    final today = now().toUtc().toIso8601String().substring(0, 10);
    _log(slug, cards, today);
    if (online ?? await anki.available()) {
      final done = await pushDirect(slug, cards, replace: replace);
      return '${cards.length} cards -> Anki desktop: $done';
    }
    final path = await buildPackage(slug, cards, today);
    return '${cards.length} cards -> $path (Anki desktop not open). '
        'Import with:\nanki ${shellWord(path)}';
  }
}

/// What the command says when its arguments are wrong.
const makeCardsUsage =
    'Usage: make_cards.py [--dry-run | --replace] <cards.json | ->   '
    '(- = stdin)';

const _flags = {'--dry-run', '--replace'};

// Python's `str` of the slug; a list or an object is no slug.
String _slug(Json spec) => switch (spec['slug']) {
  null => spec.containsKey('slug') ? 'None' : '',
  true => 'True',
  false => 'False',
  final String text => pythonStrip(text),
  final double number => pythonFloat(number),
  final int number => '$number',
  _ => throw const FormatException('the slug is no text'),
};

List<Json> _cards(Json spec) => [
  if (spec.containsKey('cards'))
    for (final card in spec['cards']! as List<Object?>) card! as Json,
];

/// The command `make_cards`: checks the cards in the file that [args] name,
/// or in [input] for `-`, shows and delivers them. The exit code: 0 when they
/// are delivered (or, with `--dry-run`, fine), otherwise 1.
Future<int> makeCardsCommand(
  List<String> args, {
  required CardDelivery delivery,
  required AppendCurrent appendCurrent,
  Stream<List<int>>? input,
  void Function(String line)? out,
  void Function(String line)? err,
}) async {
  final print = out ?? (String line) => stdout.writeln(line);
  final complain = err ?? (String line) => stderr.writeln(line);
  final flags = args.where(_flags.contains).toSet();
  final rest = [...args.where((arg) => !_flags.contains(arg))];
  if (rest.length != 1 || flags.length > 1) {
    complain(makeCardsUsage);
    return 1;
  }
  try {
    final spec = jsonDecode(
      rest.single == '-'
          ? await utf8.decodeStream(input ?? stdin)
          : readText(rest.single),
    ) as Json;
    final slug = _slug(spec);
    final cards = _cards(spec);
    final errors = delivery.rules.validate(slug, cards);
    if (errors.isNotEmpty) {
      complain('cards rejected:\n  ${errors.join('\n  ')}');
      return 1;
    }
    String table() => _writable(delivery.rules.table(cards));
    if (flags.contains('--dry-run')) {
      print(table());
      return 0;
    }
    final replace = flags.contains('--replace');
    final online = await delivery.anki.available();
    if (replace && !online) {
      complain('--replace needs Anki open (AnkiConnect); nothing changed');
      return 1;
    }
    print(table());
    print(
      await delivery.deliver(slug, cards, replace: replace, online: online),
    );
    // Delivered, so the post-mortem is done: re-tests and "solved" read this.
    appendCurrent('postmortem', {'cards': cards.length});
    return 0;
  } on Object catch (error) {
    // As in Python, whatever went wrong ends the command with 1.
    complain('make_cards: $error');
    return 1;
  }
}
