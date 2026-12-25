/// The guard's report of flagged solves, the evidence a review starts from
/// (`leetcode_coach/flagged.py`).
///
/// "Could not check" is not "nothing flagged": a report that cannot be made or
/// read throws [CouldNotCheck]; only an empty list means nothing to review.
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/flagged_cli.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Gives what `--flagged --json` prints.
typedef PrintReport = String Function();

/// The guard gave no usable report.
class CouldNotCheck implements Exception {
  /// A failure for the reason [message].
  const new(this.message);

  /// The reason.
  final String message;

  @override
  String toString() => message;
}

/// The guard's own report over [files], signed with the key in [keyPath].
PrintReport guardReport(
  GuardFiles files, {
  String keyPath = defaultKeyPath,
  DateTime? now,
}) => () {
  final lines = <String>[];
  flaggedCommand(
    files,
    asJson: true,
    key: HmacKey.read(keyPath),
    now: now,
    out: lines.add,
  );
  return lines.join('\n');
};

CouldNotCheck _fail(String reason) {
  guardLog('guard flagged report unusable: $reason');
  return CouldNotCheck(reason);
}

/// The flagged solves as [report] tells of them, the newest first.
List<Json> flaggedRows(PrintReport report) {
  final String printed;
  try {
    printed = report();
  } on Object catch (error) {
    throw _fail('the guard report failed ($error)');
  }
  final Object? parsed;
  try {
    parsed = jsonDecode(printed);
  } on FormatException catch (error) {
    throw _fail(
      'the guard CLI printed something that is not JSON (${error.message})',
    );
  }
  final rows = parsed is Json ? parsed['flagged'] : null;
  if (rows is! List<Object?>) {
    throw _fail('the guard report has no flagged list');
  }
  final found = [
    for (final row in rows)
      if (row case final Json json when json['slug'] is String) json,
  ];
  if (found.length != rows.length) {
    throw _fail('the guard report has a flagged row without a slug');
  }
  return found;
}

/// The slugs that can be reviewed now.
Set<String> flaggedSlugs(PrintReport report) => {
  for (final row in flaggedRows(report)) row['slug']! as String,
};

String _minutes(Object? seconds) =>
    seconds is int ? '${roundedEven(seconds / 60)}m' : 'n/a';

String _pairs(Object? value, {required bool timed}) {
  if (value is! Json || value.isEmpty) return 'none';
  return [
    for (final MapEntry(:key, value: n) in value.entries)
      '$key ${timed ? _minutes(n) : pythonStr(n)}',
  ].join(', ');
}

/// One flagged solve's [row] as a line.
String evidenceLine(Json row) {
  String field(String name) =>
      row.containsKey(name) ? pythonStr(row[name]) : 'n/a';
  return '${pythonStr(row['slug'])}  accepted ${field('accepted_at')}'
      '  active ${_minutes(row['active_seconds'])}'
      '  span ${_minutes(row['span_seconds'])}'
      '  failed ${_pairs(row['failed'], timed: false)}'
      '  first submit ${_minutes(row['first_submission_active_seconds'])}'
      '  tabs ${_pairs(row['tab_seconds'], timed: true)}'
      '  theory ${field('theory')}';
}
