/// Solved and total counts per difficulty, as the profile says
/// (`_progress.py`).
///
/// For display only: nothing that charges or credits may read the cache, or
/// editing it would be a bypass. "Could not check" is null, never zeros.
library;

import 'dart:io';
import 'dart:math';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

const _version = 1;

/// In the order the lock feeds them.
const difficulties = ['Easy', 'Medium', 'Hard'];

/// Solved and total counts, each keyed by the three [difficulties].
class Progress {
  /// The counts of the fetch at [fetchedAt].
  const new({
    required this.solved,
    required this.total,
    required this.fetchedAt,
  });

  /// Distinct problems solved.
  final Map<String, int> solved;

  /// LeetCode's own denominator, premium problems included.
  final Map<String, int> total;

  /// Unix seconds.
  final double fetchedAt;

  /// Solved, all difficulties.
  int get solvedAll => difficulties.fold(0, (sum, name) => sum + solved[name]!);

  /// Every problem on the site.
  int get totalAll => difficulties.fold(0, (sum, name) => sum + total[name]!);

  /// How many of [difficulty] are unsolved, never negative.
  int remaining(String difficulty) =>
      max(0, total[difficulty]! - solved[difficulty]!);
}

bool _complete(Map<String, int> counts) =>
    difficulties.every(counts.containsKey);

// From LeetCode's rows. A part answer would show as a wrong percentage.
Map<String, int>? _fromRows(Object? rows) {
  if (rows is! List) return null;
  final counts = <String, int>{};
  for (final row in rows) {
    if (row case {'difficulty': final String name, 'count': final int count}
        when difficulties.contains(name)) {
      counts[name] = count;
    }
  }
  return _complete(counts) ? counts : null;
}

// From the cache's `{"Easy": n, ...}`.
Map<String, int>? _fromCache(Object? raw) {
  if (raw is! Map) return null;
  final counts = <String, int>{
    for (final name in difficulties)
      if (raw[name] case final int count) name: count,
  };
  return _complete(counts) ? counts : null;
}

/// Reads the `data` of a progress answer; null when either half is unreadable,
/// as for an unknown user name.
Progress? parseProgress(Object? data, {required double fetchedAt}) {
  if (data is! Map) return null;
  final total = _fromRows(data['allQuestionsCount']);
  final solved = switch (data['matchedUser']) {
    {'submitStatsGlobal': {'acSubmissionNum': final Object? rows}} => _fromRows(
      rows,
    ),
    _ => null,
  };
  if (total == null || solved == null) return null;
  return Progress(solved: solved, total: total, fetchedAt: fetchedAt);
}

/// Asks LeetCode for the counts; null, with a line in the log, on any failure.
Future<Progress?> fetchProgress(
  Post post,
  String username, {
  required double now,
}) async {
  final answer = await post(progressQuery, progressVariables(username));
  if (!answer.ok) {
    final transport = answer.transportError ?? '';
    final errors = answer.errors.join(', ');
    final why = transport.isNotEmpty
        ? transport
        : (errors.isNotEmpty ? errors : 'null payload');
    guardLog("could not fetch solve progress for '$username': $why");
    return null;
  }
  final progress = parseProgress(answer.data, fetchedAt: now);
  if (progress == null) {
    guardLog("solve progress for '$username' came back unreadable");
  }
  return progress;
}

/// Writes the counts; false, with a line in the log, when it cannot.
bool writeProgressCache(String path, Progress progress) {
  final text = plainJson({
    'version': _version,
    'fetched_at': progress.fetchedAt,
    'solved': progress.solved,
    'total': progress.total,
  });
  try {
    File(path).parent.createSync(recursive: true);
    writeAtomically(path, text);
  } on FileSystemException catch (error) {
    guardLog('could not write progress cache to $path: $error');
    return false;
  }
  return true;
}

/// The cached counts, or null when there is no usable file.
Progress? readProgressCache(String path) {
  final raw = readJsonObject(path);
  if (raw == null) return null;
  // Python holds `True == 1`.
  final version = raw['version'];
  if (version != _version && version != true) {
    guardLog('progress cache at $path is not a version-$_version object');
    return null;
  }
  final fetchedAt = raw['fetched_at'];
  if (fetchedAt is! num) {
    guardLog('progress cache at $path has no usable fetched_at');
    return null;
  }
  final solved = _fromCache(raw['solved']);
  final total = _fromCache(raw['total']);
  if (solved == null || total == null) {
    guardLog('progress cache at $path has malformed counts');
    return null;
  }
  return Progress(
    solved: solved,
    total: total,
    fetchedAt: fetchedAt.toDouble(),
  );
}

/// Fetches and caches; on failure gives whatever is on disk.
Future<Progress?> refreshProgress(
  Post post,
  String username,
  String path, {
  required double now,
}) async {
  final fresh = await fetchProgress(post, username, now: now);
  if (fresh == null) return readProgressCache(path);
  writeProgressCache(path, fresh);
  return fresh;
}
