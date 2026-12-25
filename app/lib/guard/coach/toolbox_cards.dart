/// Toolbox entries as post-mortem cards, the one way to grow the toolbox
/// (`leetcode_coach/toolbox_cards.py`), and the cards block of a local reply
/// (`leetcode_coach/local_cards.py`).
///
/// A front lists the properties of an entry and the back is its name, so the
/// card asks which tool has exactly these properties. All cards share one
/// slug: the card builder makes a note's id from (slug, front), so one slug
/// means one note per entry, however many problems used it.
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/coach/card_rules.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// The slug of every toolbox card.
const toolboxSlug = 'toolbox';

const _frontPrefix = 'Toolbox: ';

/// Reads the toolbox file at [path] (`toolbox.load`). Throws
/// [FormatException] when it is no JSON object.
typedef ToolboxLoader = Json Function(String path);

/// Runs the card builder (`make_cards.py`) on the JSON [cards]; `output` is
/// its standard output followed by its error output.
typedef CardBuilder = Future<({int exitCode, String output})> Function(
  String cards,
);

/// The toolbox has no entry of the asked name.
class UnknownEntry implements Exception {
  /// An error that says [message].
  const new(this.message);

  /// Names the entry that was asked for.
  final String message;

  /// The message in quotes, as Python writes a KeyError.
  @override
  String toString() => pythonRepr(message);
}

// Python's casefold, as far as Dart's lower case needs help with it.
String _key(String text) =>
    pythonWords(text)
        .join(' ')
        .toLowerCase()
        .replaceAll('ß', 'ss')
        .replaceAll('ſ', 's')
        .replaceAll('ς', 'σ')
        .replaceAll('µ', 'μ');

List<Json> _entries(Json data) =>
    (data['entries']! as List<Object?>).cast<Json>();

List<String> _names(Json entry) => [
  entry['name']! as String,
  ...(entry['aliases']! as List<Object?>).cast<String>(),
];

/// The entry of [data] called [name], or with that alias.
Json findEntry(Json data, String name) {
  final wanted = _key(name);
  for (final entry in _entries(data)) {
    if (_names(entry).map(_key).contains(wanted)) return {...entry};
  }
  throw UnknownEntry('${pythonRepr(name)} is not in the toolbox');
}

/// The property to operation card of [entry].
Card entryCard(Json entry) => {
  'front':
      '$_frontPrefix${(entry['properties']! as List<Object?>).join(', ')}?',
  'back': '${entry['name']}',
};

/// Cards for the entries called [names], in that order.
List<Card> cardsFor(
  List<String> names, {
  required String path,
  required ToolboxLoader load,
}) {
  final data = load(path);
  return [for (final name in names) entryCard(findEntry(data, name))];
}

List<String> _problems(
  Json data,
  String name,
  List<String> aliases,
  List<String> properties,
) {
  if (pythonStrip(name).isEmpty) return ['empty name'];
  if (properties.isEmpty) return ['no properties'];
  final known = data['properties']! as Json;
  final mine = properties.toSet();
  final unknown = mine.where((one) => !known.containsKey(one)).toList()
    ..sort(compareText);
  final taken = {for (final e in _entries(data)) ..._names(e).map(_key)};
  final clash = [
    for (final one in [name, ...aliases])
      if (taken.contains(_key(one))) one,
  ];
  final problems = [
    if (unknown.isNotEmpty) 'unknown properties: ${unknown.join(', ')}',
    if (mine.length != properties.length) 'a property is listed twice',
    if (clash.isNotEmpty) 'already in the toolbox: ${clash.join(', ')}',
  ];
  if (problems.isNotEmpty) return problems;
  for (final entry in _entries(data)) {
    final theirs = (entry['properties']! as List<Object?>).toSet();
    if (theirs.containsAll(mine) || mine.containsAll(theirs)) {
      final other = pythonRepr(entry['name']! as String);
      problems.add('property set nests with $other');
    }
  }
  final candidate = <String, Object?>{'name': name, 'properties': properties};
  return problems..addAll(cardErrors(toolboxSlug, [entryCard(candidate)]));
}

List<String> _definitionProblems(
  Json vocabulary,
  List<String> properties,
  Map<String, String> definitions,
) => [
  for (final one in definitions.keys)
    if (vocabulary.containsKey(one)) 'already defined: $one',
  for (final MapEntry(:key, :value) in definitions.entries)
    if (pythonStrip(value).isEmpty) 'empty meaning: $key',
  for (final one in definitions.keys)
    if (!properties.contains(one)) 'defined but not used: $one',
];

/// Adds one entry to the toolbox at [path] and gives it back; throws
/// [FormatException] when it is refused (`append_entry`).
///
/// [definitions] adds properties that the vocabulary lacks (name to meaning);
/// each must be new and used by this entry, so that no property is ever
/// unused or silently redefined.
Json appendEntry(
  String name,
  List<String> aliases,
  List<String> properties, {
  required String path,
  required ToolboxLoader load,
  Map<String, String> definitions = const {},
}) {
  final data = load(path);
  final vocabulary = data['properties']! as Json;
  void refuse(List<String> problems) {
    if (problems.isNotEmpty) throw FormatException(problems.join('; '));
  }

  refuse(_definitionProblems(vocabulary, properties, definitions));
  vocabulary.addAll(definitions);
  refuse(_problems(data, name, aliases, properties));
  final entry = <String, Object?>{
    'name': pythonStrip(name),
    'aliases': aliases,
    'properties': properties,
  };
  (data['entries']! as List<Object?>).add(entry);
  // Written beside the target and renamed over it: a crash must not leave the
  // reviewed toolbox half a file.
  writeAtomically(path, '${unescapedJson(indentedJson(data))}\n');
  return entry;
}

final _unicodeEscape = RegExp(r'\\\\|\\u([0-9a-f]{4})');

/// [json], which holds ASCII only, as `ensure_ascii=False` writes it.
String unescapedJson(String json) =>
    json.replaceAllMapped(_unicodeEscape, (match) {
      final hex = match[1];
      final code = hex == null ? 0 : int.parse(hex, radix: 16);
      // Control characters stay escaped.
      return code < 0x7f ? match[0]! : String.fromCharCode(code);
    });

final _cardsBlock = RegExp('```cards$pythonSpace*\n(.*?)```', dotAll: true);

/// [reply] without its cards block, and what the block holds; null without
/// one. A block that is no JSON object comes as `{'invalid': ...}`.
(String, Json?) splitCards(String reply) {
  final match = _cardsBlock.firstMatch(reply);
  if (match == null) return (reply, null);
  final shown = pythonStrip(
    reply.substring(0, match.start) + reply.substring(match.end),
  );
  final Object? payload;
  try {
    payload = decodeLine(match[1]!);
  } on FormatException catch (error) {
    guardLog('the cards block is not JSON: ${error.message}');
    return (shown, {'invalid': match[1]});
  }
  return (shown, payload is Json ? payload : {'invalid': payload});
}

/// [value], read from JSON, as Python's `repr` writes it.
String _repr(Object? value) => switch (value) {
  null => 'None',
  true => 'True',
  false => 'False',
  final String text => pythonRepr(text),
  final double number => pythonFloat(number),
  final List<Object?> list => '[${list.map(_repr).join(', ')}]',
  final Json map =>
    '{${[for (final e in map.entries) _pair(e.key, e.value)].join(', ')}}',
  _ => '$value',
};

String _pair(String key, Object? value) =>
    '${pythonRepr(key)}: ${_repr(value)}';

/// What `list(value)` holds, as names of entries.
List<String> _wanted(Object? value) => switch (value) {
  final String text => [
    for (final rune in text.runes) String.fromCharCode(rune),
  ],
  final Json map => map.keys.toList(),
  final List<Object?> list when list.every((one) => one is String) =>
    list.cast<String>(),
  _ => throw FormatException('toolbox names no entries: ${jsonEncode(value)}'),
};

/// Gives the cards of [payload] to the card builder: whether they were taken,
/// and what it said.
Future<(bool, String)> deliverCards(
  Json payload, {
  required CardBuilder build,
  required String toolboxPath,
  required ToolboxLoader load,
}) async {
  if (payload.containsKey('invalid')) {
    final what = _repr(payload['invalid']);
    return (false, 'cards block is not a JSON object: $what');
  }
  var cards = payload;
  // The model names entries instead of typing fronts.
  if (payload.containsKey('toolbox')) {
    final names = _wanted(payload['toolbox']);
    try {
      cards = {
        'slug': toolboxSlug,
        'cards': cardsFor(names, path: toolboxPath, load: load),
      };
    } on UnknownEntry catch (error) {
      guardLog('cards block names an unknown entry: $error');
      return (false, error.message);
    }
  }
  final done = await build(plainJson(cards));
  return (done.exitCode == 0, pythonStrip(done.output));
}
