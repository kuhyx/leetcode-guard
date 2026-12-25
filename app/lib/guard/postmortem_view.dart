/// The tutor's post-mortem reports for the app (`_postmortem_view.py`,
/// `_web_postmortems.py`).
///
/// Display only: the signature is not checked. A file that is no report is
/// skipped with a line in the log. No report yet is `[]`; null is "reading
/// failed".
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/postmortem_rows.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

const _notReportDirs = {'dry', 'failed', 'tasks'};
const _notReportFiles = {'lessons.json', 'revisions.json'};

/// Units the snapshot carries, the newest kept.
const maxPostmortemUnits = 60;

/// The section's size in the snapshot. Over it, the oldest units lose their
/// problems and cards; their rates always go.
const int postmortemMaxBytes = 32 * 1024;

/// The JSON of the tutor's file [name] under [folder]; null (logged) when it
/// cannot be read, is no plain file, too large or no JSON.
Object? readPostmortemJson(String folder, String name) {
  final bytes = TutorFiles(folder, null).readBytes(name);
  if (bytes == null) return null;
  try {
    // Dart would drop a byte order mark; Python finds no JSON behind one.
    if (bytes case [0xef, 0xbb, 0xbf, ...]) {
      throw const FormatException('byte order mark');
    }
    return decodeLine(utf8.decode(bytes));
  } on FormatException catch (error) {
    guardLog('tutor file $folder/$name is not valid JSON: $error');
    return null;
  }
}

/// The names in [folder]; nothing when it cannot be listed.
List<String> _names(String folder) {
  try {
    final entries = Directory(folder).listSync(followLinks: false);
    return [
      for (final entry in entries)
        entry.path.substring(entry.path.lastIndexOf('/') + 1),
    ]..sort(compareText);
  } on FileSystemException {
    return const [];
  }
}

/// Every `<subject>/<unit>.json` under [root], by folder, then file.
Iterable<String> _reports(String root) sync* {
  for (final folder in _names(root)) {
    if (_notReportDirs.contains(folder)) continue;
    for (final name in _names('$root/$folder')) {
      if (name.endsWith('.json') && !_notReportFiles.contains(name)) {
        yield '$folder/$name';
      }
    }
  }
}

/// The display row of the highest revision in [doc], or null when [doc] is no
/// report.
Json? _unitRow(Object? doc) {
  if (doc is! Json || doc['kind'] != 'postmortem_report') return null;
  if ((doc['subject'], doc['unit']) case (
    final String subject,
    final String unit,
  )) {
    final revisions = objects(doc['revisions']);
    if (revisions.isEmpty) return null;
    int rev(Json one) => count(one['rev']) ?? 0;
    final latest = revisions.reduce((a, b) => rev(b) > rev(a) ? b : a);
    final rates = switch (latest['one_shot']) {
      final Json rates => rates,
      _ => const <String, Object?>{},
    };
    return {
      'subject': subject,
      'unit': unit,
      'rev': count(latest['rev']),
      'at': count(latest['at']),
      'post': pair(rates['post']),
      'pre': pair(rates['pre']),
      'problems': [
        for (final row in objects(latest['problems'])) problemRow(row),
      ],
      'cards': cardChips(latest),
    };
  }
  return null;
}

/// Every report's latest revision under the tutor's folder [tutor], oldest
/// first. Throws [FormatException] where Python raises.
List<Json> readPostmortems(String tutor) {
  final root = '$tutor/postmortems';
  final rows = <Json>[];
  for (final path in _reports(root)) {
    final doc = readPostmortemJson(root, path);
    final row = _unitRow(doc);
    if (row != null) {
      rows.add(row);
    } else {
      guardLog('skipping $root/$path: not a post-mortem report');
    }
  }
  int order((int, Json) a, (int, Json) b) {
    var by = ((a.$2['at'] as int?) ?? 0).compareTo((b.$2['at'] as int?) ?? 0);
    for (final key in const ['subject', 'unit']) {
      if (by == 0) by = compareText(a.$2[key]! as String, b.$2[key]! as String);
    }
    return by != 0 ? by : a.$1.compareTo(b.$1);
  }

  return [for (final (_, row) in rows.indexed.toList()..sort(order)) row];
}

/// [readPostmortems], or null (logged) when it fails.
List<Json>? _readOrNull(String tutor) {
  try {
    return readPostmortems(tutor);
  } on Object catch (error) {
    // Python catches every Exception, TypeError among them.
    guardLog('post-mortem view failed, section unknown: $error');
    return null;
  }
}

/// The snapshot's `postmortems` section, held to [maxBytes].
List<Json>? snapshotPostmortems(
  String tutor, {
  int maxBytes = postmortemMaxBytes,
}) {
  final all = _readOrNull(tutor);
  if (all == null) return null;
  final skip = all.length - maxPostmortemUnits;
  final rows = skip > 0 ? all.sublist(skip) : all;
  for (final row in rows) {
    if (canonicalJson(rows).length <= maxBytes) break;
    row['problems'] = null;
    row['cards'] = null;
  }
  return rows;
}

/// The answer of `GET /api/postmortems`: all of it, with no size cap.
Json postmortemsPayload(String tutor) => {'postmortems': _readOrNull(tutor)};
