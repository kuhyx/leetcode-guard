/// `--flagged`: solves that took long although their theory was taught
/// (`_flagged_cli.py`).
///
/// It reads the ledger, `attempts.json` and the coach log and writes nothing
/// else. A terminal diagnostic: nothing that decides may import it.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/coach_reviews.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solve_report.dart';

String _minutes(int seconds) => '${roundedEven(seconds / 60)}m';

/// One flagged solve's row of the report: what a review starts from.
String flaggedLine(Map<String, Object?> row) {
  final {
    'slug': slug as String,
    'active_seconds': active as int,
    'span_seconds': span as int?,
    'first_submission_active_seconds': first as int,
    'failed': failed as Map<String, int>,
    'tab_seconds': tabs as Map<String, int>,
  } = row;
  final failures = [
    for (final MapEntry(:key, :value) in failed.entries) '$value $key',
  ].join(', ');
  final perTab = [
    for (final MapEntry(:key, :value) in tabs.entries)
      '$key ${_minutes(value)}',
  ].join(' ');
  return '$slug  active ${_minutes(active)}  '
      'span ${span == null ? 'n/a' : _minutes(span)}'
      '  failed ${failures.isEmpty ? 'none' : failures}'
      '  first submit ${_minutes(first)}'
      '  tabs $perTab';
}

/// Counts and the share of fast solves; `n/a` when nothing was measured.
String summaryLine(Map<String, Object?> report) {
  final {
    'measured': measured as List<Object?>,
    'unknown': unknown as List<Object?>,
    'under_10_min_share': share as double?,
  } = report;
  final shown = share == null ? 'n/a' : '${roundedEven(share * 100)}%';
  return 'measured ${measured.length}, unknown ${unknown.length}, '
      'under 10 min $shown';
}

Object? _sortedKeys(Object? value) => switch (value) {
  final Map<String, Object?> map => {
    for (final key in map.keys.toList()..sort()) key: _sortedKeys(map[key]),
  },
  final List<Object?> list => [for (final item in list) _sortedKeys(item)],
  _ => value,
};

/// Prints the flagged solves and a summary, or with [asJson] the whole report;
/// gives the exit code. A solve the coach reviewed is not flagged.
int flaggedCommand(
  GuardFiles files, {
  required bool asJson,
  required HmacKey? key,
  DateTime? now,
  void Function(String line)? out,
}) {
  final print = out ?? (String line) => stdout.writeln(line);
  final report = loadReport(
    files,
    key: key,
    now: now,
    cleared: reviewedSlugs(files.coachSessions),
  );
  if (asJson) {
    print(indentedJson(_sortedKeys(report)));
    return 0;
  }
  for (final row in report['flagged']! as List<Map<String, Object?>>) {
    print(flaggedLine(row));
  }
  print(summaryLine(report));
  return 0;
}
