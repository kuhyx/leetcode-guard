/// Reading the coach's session files as Python does, for the two readers
/// (`_coach_log.py`, `_coach_reviews.py`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/day_cost.dart';

/// What `str.splitlines` cuts at.
final _lineEnd = RegExp('\r\n|[\n\r\v\f\x1c\x1d\x1e\x85\u2028\u2029]');

/// Nothing but what `str.isspace` calls space.
final _blank = RegExp(
  '^[\t-\r\x1c- \x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]*\$',
);

/// A string, or one of the words Python's JSON has on top of the standard.
final _words = RegExp(r'"[^"\\]*(?:\\.[^"\\]*)*"|-?Infinity|NaN');

final _datedName = RegExp(r'^(\d{4}-\d{2}-\d{2})-([^\n]+)$');

/// Whether [text] is empty after Python's `strip()`.
bool isBlank(String text) => _blank.hasMatch(text);

/// The lines of the UTF-8 file at [path]. Throws [FileSystemException] or
/// [FormatException] when it cannot be read.
List<String> readLines(String path) {
  final bytes = File(path).readAsBytesSync();
  var text = utf8.decode(bytes);
  // Dart drops a byte order mark; Python keeps it and finds no JSON there.
  if (bytes case [0xef, 0xbb, 0xbf, ...]) text = '\ufeff$text';
  return text.split(_lineEnd);
}

/// [line] as `json.loads` reads it, except that NaN and the infinities come
/// out as null. Throws [FormatException] when it is no JSON.
Object? decodeLine(String line) => jsonDecode(
  line.replaceAllMapped(_words, (m) => m[0]!.startsWith('"') ? m[0]! : 'null'),
);

/// The `*.jsonl` entries of [folder] in Python's order: by code point.
/// Throws [FileSystemException] when the folder cannot be listed.
List<String> sessionPaths(String folder) {
  final paths = [
    for (final entry in Directory(folder).listSync(followLinks: false))
      if (entry.path.endsWith('.jsonl')) entry.path,
  ];
  return paths..sort(compareText);
}

/// [a] against [b] as Python compares them: by code point.
int compareText(String a, String b) {
  final one = a.runes.iterator;
  final other = b.runes.iterator;
  while (one.moveNext()) {
    if (!other.moveNext()) return 1;
    if (one.current != other.current) return one.current - other.current;
  }
  return other.moveNext() ? -1 : 0;
}

/// The file name of [path] without `.jsonl`, as `Path.stem` gives it.
String sessionStem(String path) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  return name == '.jsonl' ? name : name.substring(0, name.length - 6);
}

/// `2026-10-23-missing-number` as slug and day; a stem without a real date
/// stays whole and has none.
({String slug, String? day}) sessionName(String stem) {
  final match = _datedName.firstMatch(stem);
  if (match != null) {
    final day = match[1]!;
    // Python has no year 0.
    if (!day.startsWith('0000') && Day.parse(day) != null) {
      return (slug: match[2]!, day: day);
    }
  }
  return (slug: stem, day: null);
}
