/// `delayed_checks_seen.json`: what was offered as a delayed check, and when it
/// was solved (`_delayed_seen.py`).
///
/// Display data for the tutor's post-mortem: not signed, and only written by
/// the harvest's delayed line.
library;

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

const _version = 1;
const _kinds = {'requeue', 'twin'};

/// One recorded delayed check. Times are unix seconds.
class Seen {
  /// A check of [kind] in [unit], visible since [offeredAt].
  const new({
    required this.kind,
    required this.unit,
    required this.offeredAt,
    this.submissionId,
    this.solvedAt,
  });

  /// `requeue` or `twin`.
  final String kind;

  /// The curriculum unit or tutor module.
  final String unit;

  /// When it became visible.
  final double offeredAt;

  /// The first accepted submission since then, if any.
  final String? submissionId;

  /// When that was submitted.
  final double? solvedAt;

  /// The record in [row], or null for anything not of the shape written.
  static Seen? parse(Object? row) {
    if (row is! Map<String, Object?>) return null;
    final offered = row['offered_at'];
    final kind = row['kind'];
    final unit = row['unit'];
    final accepted = row['accepted_submission_id'];
    final solved = row['solved_at'];
    if (offered is! num || !_kinds.contains(kind) || unit is! String) {
      return null;
    }
    if (accepted is! String?) return null;
    return Seen(
      kind: '$kind',
      unit: unit,
      offeredAt: offered.toDouble(),
      submissionId: accepted,
      solvedAt: solved is num ? solved.toDouble() : null,
    );
  }

  /// The row as written.
  Map<String, Object?> toJson() => {
    'kind': kind,
    'unit': unit,
    'offered_at': offeredAt,
    'accepted_submission_id': submissionId,
    'solved_at': solvedAt,
  };
}

/// Every readable record by slug; empty when absent or malformed.
Map<String, Seen> readSeen(String path) {
  final document = readJsonObject(path);
  if (document == null) return {};
  final checks = document['checks'];
  if (checks is! Map<String, Object?>) {
    guardLog('delayed checks record $path has no checks, ignored');
    return {};
  }
  final found = <String, Seen>{};
  for (final MapEntry(key: slug, value: raw) in checks.entries) {
    if (Seen.parse(raw) case final row?) {
      found[slug] = row;
    } else {
      guardLog('delayed checks record $path: $slug malformed, ignored');
    }
  }
  return found;
}

/// Runs [body] while it holds the lock of the record at [path]; null when the
/// lock cannot be had.
Future<T?> lockedSeen<T extends Object>(
  String path,
  Future<T> Function() body, {
  LockTiming timing = const LockTiming(),
}) => withFileLock(_lockPath(path), body, timing: timing);

String _lockPath(String path) {
  final dot = path.lastIndexOf('.');
  final stem = dot > path.lastIndexOf('/') + 1 ? path.substring(0, dot) : path;
  return '$stem.lock';
}

/// Replaces the record. Throws a `FileSystemException` when it cannot.
void writeSeen(Map<String, Seen> records, String path) {
  final slugs = records.keys.toList()..sort();
  writeAtomically(
    path,
    indentedJson({
      'version': _version,
      'checks': {for (final slug in slugs) slug: records[slug]!.toJson()},
    }),
  );
}
