/// The statement's worked examples and the starter's function name, for
/// run_code (`leetcode_coach/relay/examples.py`).
///
/// LeetCode writes an example as `Input:` / `Output:` lines, with or without
/// bold, code spans or a fence, so one line scan reads all of them. A value
/// that is not JSON skips that example: running kuhy's code against a guessed
/// input would report a wrong "got". Examples keep the number of their place in
/// the statement, and only the text above the first `## ` heading is scanned.
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/ledger.dart' show guardLog;
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/sync_records.dart' show pythonStrip;

/// Python's `\s`.
const _s = '[$_asciiSpace$_otherSpace]';
const _asciiSpace = r'\t-\r\x1c-\x20\x85\xa0';
const _otherSpace = r'\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000';

/// Python's `\w`.
const _w = r'[\p{L}\p{N}_]';

/// A JavaScript name.
const _name = r'([A-Za-z_$][\p{L}\p{N}_$]*)';

final List<RegExp> _nameRes = [
  RegExp(
    '(?<!$_w)(?:var|let|const)$_s+$_name$_s*=$_s*(?:function(?!$_w)|\\()',
    unicode: true,
  ),
  RegExp('(?<!$_w)function$_s+$_name$_s*\\(', unicode: true),
];
final _label = RegExp(
  '^(Input|Output)$_s*:$_s*(.*)\$',
  unicode: true,
  dotAll: true,
);
final _pair = RegExp(
  '^([A-Za-z_]$_w*)$_s*=$_s*(.+)\$',
  unicode: true,
  dotAll: true,
);
const _starter = '## Starter code';

/// A string, a number, or one of the words Python's JSON adds.
final _token = RegExp(
  r'"[^"\\]*(?:\\.[^"\\]*)*"|-?Infinity|NaN|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?',
);
final _whole = RegExp(r'^-?(0|[1-9][0-9]*)$');

/// Marks what `jsonDecode` cannot hold; no statement writes this.
const _mark = '\u0000py:';

/// An integer beyond 64 bits, kept as Python keeps it: by its digits.
class BigNumber {
  /// The integer written [text].
  const new(this.text);

  /// Its digits.
  final String text;
}

Object? _restore(Object? value) => switch (value) {
  final Map<String, Object?> map => {
    for (final e in map.entries) e.key: _restore(e.value),
  },
  final List<Object?> list => [for (final one in list) _restore(one)],
  final String text when text.startsWith(_mark) => switch (text.substring(
    _mark.length,
  )) {
    'NaN' => double.nan,
    'Infinity' => double.infinity,
    '-Infinity' => double.negativeInfinity,
    final digits => BigNumber(digits),
  },
  _ => value,
};

/// [text] as `json.loads` reads it; [FormatException] when it is no JSON.
Object? loadsPython(String text) {
  final plain = text.replaceAllMapped(_token, (m) {
    final token = m[0]!;
    if (token.startsWith('"')) return token;
    if (token.endsWith('NaN') || token.endsWith('Infinity')) {
      return jsonEncode('$_mark$token');
    }
    if (!_whole.hasMatch(token)) return token;
    // An integer has no minus zero.
    if (token == '-0') return '0';
    return int.tryParse(token) == null ? jsonEncode('$_mark$token') : token;
  });
  return _restore(jsonDecode(plain));
}

/// [value] as `json.dumps(value, separators=(",", ":"), ensure_ascii=False)`,
/// or with [ascii] as `json.dumps(value)`.
String dumpsPython(Object? value, {bool ascii = false}) {
  final item = ascii ? ', ' : ',';
  final colon = ascii ? ': ' : ':';
  String text(String one) => ascii ? plainJson(one) : jsonEncode(one);
  String write(Object? one) => switch (one) {
    final Map<String, Object?> map =>
      '{${map.entries.map((e) {
        return '${text(e.key)}$colon${write(e.value)}';
      }).join(item)}}',
    final List<Object?> list => '[${list.map(write).join(item)}]',
    final String string => text(string),
    final double number => pythonFloat(number),
    final BigNumber big => big.text,
    _ => jsonEncode(one),
  };
  return write(value);
}

/// One worked example: its number, the call's arguments, the answer.
class Example {
  /// An example.
  const new(this.n, this.args, this.expected);

  /// Its place in the statement, from 1.
  final int n;

  /// What the function is called with.
  final List<Object?> args;

  /// What it must give.
  final Object? expected;
}

/// The function the starter code declares (starter section first).
String? functionName(String statement) {
  final cut = statement.indexOf(_starter);
  final starter = cut < 0
      ? statement
      : statement.substring(cut + _starter.length);
  for (final text in [starter, statement]) {
    for (final pattern in _nameRes) {
      if (pattern.firstMatch(text) case final match?) return match[1];
    }
  }
  return null;
}

/// [text] split on commas outside brackets and string literals.
List<String> splitTopLevel(String text) {
  final parts = <String>[];
  var depth = 0;
  var quoted = false;
  var escaped = false;
  var start = 0;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (escaped) {
      escaped = false;
    } else if (quoted) {
      escaped = ch == r'\';
      quoted = ch != '"';
    } else if (ch == '"') {
      quoted = true;
    } else if ('[{('.contains(ch)) {
      depth++;
    } else if (']})'.contains(ch)) {
      depth--;
    } else if (ch == ',' && depth == 0) {
      parts.add(text.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(text.substring(start));
  return parts.map(pythonStrip).toList();
}

/// The values of `a = 1, b = [2]`; [FormatException] when one is not JSON.
List<Object?> _arguments(String text) => [
  for (final part in splitTopLevel(text))
    if (_pair.firstMatch(part) case final match?)
      loadsPython(match[2]!)
    else
      throw FormatException('not a name = value pair', part),
];

/// A line without markdown emphasis, code ticks and (nb)spaces around it.
String _clean(String line) =>
    pythonStrip(line.replaceAll('**', '').replaceAll('`', ''));

/// The statement above its first `## ` section (starter, hints).
String _above(String statement) {
  if (statement.startsWith('## ')) return '';
  final cut = statement.indexOf('\n## ');
  return cut < 0 ? statement : statement.substring(0, cut + 1);
}

/// What `str.splitlines` cuts at.
final _lineEnd = RegExp('\r\n|[\n\r\v\f\x1c\x1d\x1e\x85\u2028\u2029]');

/// The starter's function name and every example that parses.
(String?, List<Example>) parseExamples(String statement) {
  final found = <Example>[];
  String? pending;
  var number = 0;
  for (final line in _above(statement).split(_lineEnd)) {
    final match = _label.firstMatch(_clean(line));
    if (match == null) continue;
    final value = pythonStrip(match[2]!);
    if (match[1] == 'Input') {
      pending = value;
      continue;
    }
    if (pending == null) continue;
    number++;
    try {
      found.add(Example(number, _arguments(pending), loadsPython(value)));
    } on FormatException catch (error) {
      guardLog('example $number skipped, not runnable: ${error.message}');
    }
    pending = null;
  }
  return (functionName(statement), found);
}
