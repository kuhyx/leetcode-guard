/// Two programs that print what happened before: kuhy's own submissions on a
/// problem (`leetcode_coach/history.py`) and one row per session file
/// (`leetcode_coach/report.py`).
///
/// The submissions are the copy the guard keeps for display. Nothing here
/// writes, and nothing here decides anything.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/history_store.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// How many submissions are printed, the newest first.
const historyShown = 12;

/// Code longer than this many characters is cut.
const historyCodeChars = 1500;

/// The word after `leetcode` that prints the report.
const reportCommand = 'report';

/// The slug in [text]. Throws [FormatException] for anything else.
String historySlug(String text) {
  final address = RegExp(r'leetcode\.(?:com|cn)/problems/([a-z0-9-]+)');
  if (address.firstMatch(text)?[1] case final slug?) return slug;
  if (validHistorySlug(text)) return text;
  throw FormatException('not a LeetCode slug: ${pythonRepr(text)}');
}

/// The last second of the year 9999, where Python's dates end.
const _lastSecond = 253402300799;
const _firstSecond = -62135596800;

int _stamp(Object? raw) => raw is int ? raw : 0;

String _when(Object? raw) {
  if (raw is! int || raw < _firstSecond || raw > _lastSecond) return '?';
  final time = DateTime.fromMillisecondsSinceEpoch(raw * 1000, isUtc: true);
  String two(int n) => '$n'.padLeft(2, '0');
  return '${'${time.year}'.padLeft(4, '0')}-${two(time.month)}-'
      '${two(time.day)} ${two(time.hour)}:${two(time.minute)} UTC';
}

String _submission(Json item) {
  String field(String key) =>
      item.containsKey(key) ? pythonStr(item[key]) : '?';
  final head =
      '### ${field('status')} - ${_when(item['timestamp'])} - '
      '${field('lang')}, ${field('runtime')}, ${field('memory')}';
  final code = item['code'];
  if (code is! String) return '$head\n(code not mirrored yet)';
  final cut = code.runes.length > historyCodeChars;
  final shown = cut
      ? String.fromCharCodes(code.runes.take(historyCodeChars))
      : code;
  return '$head\n```\n$shown${cut ? '\n[cut]' : ''}\n```';
}

Object? _mirrored(String path) {
  try {
    final bytes = File(path).readAsBytesSync();
    // Python finds no JSON behind a byte order mark, which Dart would drop.
    if (bytes case [0xef, 0xbb, 0xbf, ...]) return null;
    return decodeLine(utf8.decode(bytes));
  } on FileSystemException catch (error) {
    guardLog('the submission mirror cannot be read: $error');
  } on FormatException catch (error) {
    guardLog('the submission mirror is not JSON: ${error.message}');
  }
  return null;
}

/// The submissions on the problem [text] names, as markdown. Throws
/// [FormatException] when it names none.
String renderHistory(GuardFiles files, String text) {
  final slug = historySlug(text);
  final path = historyPath(files, slug);
  if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
    return 'No mirrored submissions for $slug yet.';
  }
  final data = _mirrored(path);
  final rows = data is Json ? data['submissions'] : null;
  if (rows is! List<Object?>) {
    return 'The submission mirror for $slug is unreadable.';
  }
  final items = rows.whereType<Json>().toList().indexed.toList()
    ..sort((a, b) {
      final newer = _stamp(b.$2['timestamp'])
          .compareTo(_stamp(a.$2['timestamp']));
      return newer != 0 ? newer : a.$1.compareTo(b.$1);
    });
  final accepted = items.where((e) => e.$2['status'] == 'Accepted').length;
  final title = '${items.length} submissions ($accepted accepted)';
  return [
    "# kuhy's submissions on $slug: $title",
    for (final (_, item) in items.take(historyShown)) _submission(item),
    if (items.length > historyShown)
      '(${items.length - historyShown} older not shown)',
  ].join('\n\n');
}

/// Prints the summary of the one problem in [argv]; 1 for bad input.
int historyMain(
  List<String> argv, {
  required GuardFiles files,
  required StringSink out,
  required StringSink err,
}) {
  if (argv.length != 1) {
    err.writeln('usage: history.py <url-or-slug>');
    return 1;
  }
  try {
    out.writeln(renderHistory(files, argv.single));
  } on FormatException catch (error) {
    err.writeln(error.message);
    return 1;
  }
  return 0;
}

const _rungs = ['H0', 'H1', 'H2', 'H3'];
const _widths = [36, 17, 10, 8];

String _line(List<String> columns) => [
  for (final (i, width) in _widths.indexed) padded(columns[i], width),
  columns.last,
].join();

String _requirementsFirst(List<Json> events) {
  var seen = false;
  for (final event in events) {
    if (event['event'] == 'req') seen = true;
    if (event['event'] == 'code') return seen ? 'y' : 'n';
  }
  return '-';
}

/// The report's line for the session file at [path]: every `req_check`
/// verdict, because how it went to `pass` is the story.
String reportRow(String path) {
  final events = readSession(path);
  final rungs = [
    for (final event in events)
      if (event case {'event': 'rung', 'rung': final String rung}
          when _rungs.contains(rung))
        _rungs.indexOf(rung),
  ]..sort();
  final verdicts = [
    for (final event in events)
      if (event['event'] == 'req_check') pythonStr(event['verdict']),
  ];
  final name = path.substring(path.lastIndexOf('/') + 1);
  return _line([
    if (name == '.jsonl') name else name.substring(0, name.length - 6),
    _requirementsFirst(events),
    if (rungs.isEmpty) '-' else _rungs[rungs.last],
    if (events.any((e) => e['event'] == 'reveal')) 'y' else 'n',
    if (verdicts.isEmpty) '-' else verdicts.join(','),
  ]);
}

/// Prints a row for every session file of [logs]; [argv] is not looked at.
int reportMain(
  List<String> argv, {
  required SessionLogs logs,
  required StringSink out,
  required StringSink err,
}) {
  var paths = const <String>[];
  try {
    paths = sessionPaths(logs.folder);
  } on FileSystemException catch (error) {
    guardLog('no session folder to report on: $error');
  }
  if (paths.isEmpty) {
    out.writeln('no coach sessions yet in ${logs.folder}');
    return 0;
  }
  out.writeln(
    _line(['problem', 'req-before-code', 'max-rung', 'reveal', 'req_check']),
  );
  for (final path in paths) {
    out.writeln(reportRow(path));
  }
  return 0;
}
