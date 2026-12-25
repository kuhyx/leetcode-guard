/// Python's text rules that Dart lacks and the ported coach texts rest on.
library;

/// What `\s` and `str.strip` call space, as a RegExp class.
const pythonSpace =
    r'[\t-\r\x1c- \x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]';

/// What `\w` matches, as a class of a `unicode: true` RegExp.
const pythonWord = r'[\p{L}\p{N}_]';

final _hidden = RegExp(r'\p{C}|[^\P{Z} ]', unicode: true);
final _dottedI = RegExp('[\u0130\u0131]');

/// [text] as Python's `repr` writes it.
String pythonRepr(String text) {
  final quote = text.contains("'") && !text.contains('"') ? '"' : "'";
  final body = text
      .replaceAll(r'\', r'\\')
      .replaceAll(quote, '\\$quote')
      .replaceAllMapped(_hidden, (match) {
        final code = match[0]!.runes.single;
        String hex(int digits) => code.toRadixString(16).padLeft(digits, '0');
        return switch (code) {
          9 => r'\t',
          10 => r'\n',
          13 => r'\r',
          < 0x100 => '\\x${hex(2)}',
          < 0x10000 => '\\u${hex(4)}',
          _ => '\\U${hex(8)}',
        };
      });
  return '$quote$body$quote';
}

/// [text] for a RegExp that ignores case: `re.IGNORECASE` also takes the
/// Turkish dotted and dotless i for an i, which Dart does not.
String foldedI(String text) => text.replaceAll(_dottedI, 'i');

final _spaces = RegExp('$pythonSpace+');

/// The words of [text], as `str.split()` finds them.
List<String> pythonWords(String text) => [
  for (final word in text.split(_spaces))
    if (word.isNotEmpty) word,
];
