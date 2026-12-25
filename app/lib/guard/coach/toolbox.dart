/// The operation toolbox, the entries a reply
/// names, and the pieces of Python's text rules
/// that the gates share.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// Python's `\s` and `str.isspace`, as a RegExp class.
const pySpace =
    r'[\t-\r\x1c- \x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]';

/// Python's `\w`; needs `unicode: true`.
const pyWord = r'[\p{L}\p{N}_]';

/// Python's `\b`; needs `unicode: true`.
const pyBound = '(?:(?<=$pyWord)(?!$pyWord)|(?<!$pyWord)(?=$pyWord))';

final _edges = RegExp('^$pySpace+|(?<!$pySpace)$pySpace+\$');
final _spaces = RegExp('$pySpace+');

/// Python's `str.strip()`.
String pyStrip(String text) => text.replaceAll(_edges, '');

/// Every whitespace run as one space, stripped.
String squash(String text) => pyStrip(text.replaceAll(_spaces, ' '));

/// [source] with the two letters Python's IGNORECASE also reads as `i`.
String dotlessToo(String source) =>
    source.replaceAll(RegExp('[iI]'), r'[i\u0130\u0131]');

/// One operation: how it is called and which properties it has.
class Entry {
  /// An entry called [name].
  const new(this.name, {this.aliases = const [], this.properties = const []});

  /// How it is called.
  final String name;

  /// Its other names.
  final List<String> aliases;

  /// What it can do, in the toolbox's vocabulary.
  final List<String> properties;

  /// The name first, then every alias.
  List<String> get names => [name, ...aliases];
}

/// All entries plus the property vocabulary (name to meaning).
class Toolbox {
  /// Empty unless given.
  const new({this.entries = const [], this.properties = const {}});

  /// The operations.
  final List<Entry> entries;

  /// Each property's one-line meaning, in the file's order.
  final Map<String, String> properties;
}

/// The JSON file at [path] as Python reads it. Throws [FileSystemException] or
/// [FormatException].
Object? readJsonFile(String path) {
  final bytes = File(path).readAsBytesSync();
  // Python finds no JSON behind a byte order mark; Dart would drop it.
  if (bytes case [0xef, 0xbb, 0xbf, ...]) {
    throw const FormatException('Unexpected UTF-8 BOM');
  }
  return decodeLine(utf8.decode(bytes));
}

/// The parsed toolbox at [path]. Throws [FileSystemException] or
/// [FormatException].
Map<String, Object?> loadToolbox(String path) => switch (readJsonFile(path)) {
  final Map<String, Object?> data => data,
  _ => throw const FormatException('the toolbox is no object'),
};

/// [value] as a list of strings; [what] names it in the error.
List<String> strings(Object? value, String what) {
  if (value is List<Object?> && value.every((v) => v is String)) {
    return value.cast<String>().toList();
  }
  throw FormatException('$what must be a list of strings');
}

Entry _entry(Object? raw) {
  if (raw case {'name': final String name}) {
    return Entry(
      name,
      aliases: strings(
        raw.containsKey('aliases') ? raw['aliases'] : const <Object?>[],
        'aliases',
      ),
      properties: strings(
        raw.containsKey('properties') ? raw['properties'] : const <Object?>[],
        'properties',
      ),
    );
  }
  throw const FormatException('every entry needs a string name');
}

/// [raw] as a typed toolbox. Throws [FormatException] when it is none.
Toolbox typedToolbox(Object? raw) {
  if (raw is! Map<String, Object?> || raw['entries'] is! List<Object?>) {
    throw const FormatException(
      'the toolbox must be an object with an entries list',
    );
  }
  final props = raw.containsKey('properties')
      ? raw['properties']
      : const <String, Object?>{};
  if (props is! Map<String, Object?> ||
      !props.values.every((v) => v is String)) {
    throw const FormatException(
      'properties must map each name to a one-line meaning',
    );
  }
  return Toolbox(
    entries: [for (final e in raw['entries']! as List<Object?>) _entry(e)],
    properties: props.cast<String, String>(),
  );
}

/// The typed toolbox at [path], or an empty one, so the gates fail open.
Toolbox loadToolboxSafe(String path) {
  try {
    return typedToolbox(readJsonFile(path));
  } on Exception catch (error) {
    guardLog('toolbox $path is unusable, checks fail open: $error');
    return const Toolbox();
  }
}

/// A whole-token match of [name]: no word character on either side, since `\b`
/// does not work next to a symbol alias like `^`.
RegExp _named(String name) {
  final words = pyStrip(name)
      .split(_spaces)
      .map((w) => dotlessToo(RegExp.escape(w)));
  return RegExp(
    '(?<!$pyWord)${words.join('$pySpace+')}(?!$pyWord)',
    caseSensitive: false,
    unicode: true,
  );
}

bool _names(String text, Entry entry) =>
    entry.names.any((n) => pyStrip(n).isNotEmpty && _named(n).hasMatch(text));

/// Entry names in [reply] that nothing in [allowed] already named.
List<String> leakedNames(String reply, List<String> allowed, Toolbox box) {
  final seen = allowed.join('\n');
  return [
    for (final e in box.entries)
      if (_names(reply, e) && !_names(seen, e)) e.name,
  ];
}
