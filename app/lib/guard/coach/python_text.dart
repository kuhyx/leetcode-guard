/// What Python calls white space and how it quotes a string, for the texts
/// the coach prints and compares (`str.strip`, `repr`, `re`'s `\s`,
/// `json.dumps`).
library;

import 'package:leetcode_guard/guard/signed_json.dart';

/// The characters of `str.isspace`, for a character class.
const pythonSpace =
    r'[\t-\r\x1c- \x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]';

final _before = RegExp('^$pythonSpace+');
final _after = RegExp('$pythonSpace+\$');
final _hidden = RegExp(r'[\p{C}\p{Z}]', unicode: true);

/// [text] as `str.lstrip` leaves it.
String trimStart(String text) => text.replaceFirst(_before, '');

/// [text] as `str.rstrip` leaves it.
String trimEnd(String text) => text.replaceFirst(_after, '');

/// [text] as `str.strip` leaves it.
String trimBoth(String text) => trimEnd(trimStart(text));

String _escaped(int rune) {
  final hex = rune.toRadixString(16);
  if (rune < 0x100) return '\\x${hex.padLeft(2, '0')}';
  if (rune < 0x10000) return '\\u${hex.padLeft(4, '0')}';
  return '\\U${hex.padLeft(8, '0')}';
}

/// [text] as Python's `repr` writes it.
String pythonRepr(String text) {
  final quote = text.contains("'") && !text.contains('"') ? '"' : "'";
  final out = StringBuffer(quote);
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    out.write(switch (char) {
      '\t' => r'\t',
      '\n' => r'\n',
      '\r' => r'\r',
      ' ' => ' ',
      r'\' => r'\\',
      _ when char == quote => '\\$char',
      _ when _hidden.hasMatch(char) => _escaped(rune),
      _ => char,
    });
  }
  return '$out$quote';
}

final _escape = RegExp(r'\\(?:u([0-9a-f]{4})|.)');

/// [value] as `json.dumps(value, ensure_ascii=False)`: letters of every
/// language stay as they are.
String unicodeJson(Object? value) =>
    plainJson(value).replaceAllMapped(_escape, (match) {
      final code = int.parse(match[1] ?? '0', radix: 16);
      return code < 0x7f ? match[0]! : String.fromCharCode(code);
    });

/// A value read from JSON as `str` writes it.
String pythonStr(Object? value) => value is String ? value : _repr(value);

String _repr(Object? value) => switch (value) {
  null => 'None',
  true => 'True',
  false => 'False',
  final double number => pythonFloat(number),
  final String text => pythonRepr(text),
  final List<Object?> items => '[${items.map(_repr).join(', ')}]',
  final Map<Object?, Object?> map => '{${map.entries.map(_pair).join(', ')}}',
  _ => '$value',
};

String _pair(MapEntry<Object?, Object?> entry) =>
    '${_repr(entry.key)}: ${_repr(entry.value)}';

/// [text] as `str.ljust` pads it: by code point.
String padded(String text, int width) =>
    '$text${' ' * (width > text.runes.length ? width - text.runes.length : 0)}';

/// What `\w` matches, as a class of a `unicode: true` RegExp.
const pythonWord = r'[\p{L}\p{N}_]';

final _dottedI = RegExp('[\u0130\u0131]');

/// [text] for a RegExp that ignores case: `re.IGNORECASE` also takes the
/// Turkish dotted and dotless i for an i, which Dart does not.
String foldedI(String text) => text.replaceAll(_dottedI, 'i');

final _spaces = RegExp('$pythonSpace+');

/// The words of [text], as `str.split()` finds them.
List<String> pythonWords(String text) => [
  for (final word in text.split(_spaces))
    if (word.isNotEmpty) word,
];
