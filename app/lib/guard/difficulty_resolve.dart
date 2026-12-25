/// Writing the signed difficulty rows: the pool first, then LeetCode
/// (`_difficulty_resolve.py`, `_difficulty_negative.py`).
///
/// A problem LeetCode answers without a difficulty never gets a row, so it is
/// marked and asked about once a day. The marks are unsigned and only schedule
/// requests: editing them can delay a lookup, never change a weight.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';

/// Lookups per call; the rest wait for a later tick.
const defaultMaxFetch = 5;

/// How long an unresolved problem is left alone.
const int retrySeconds = 24 * 3600;

/// One public request per unknown problem.
const difficultyQuery = r'''

query questionDifficulty($titleSlug: String!) {
  question(titleSlug: $titleSlug) {
    titleSlug
    difficulty
  }
}
''';

/// What one [resolveDifficulties] call did: rows written, lookups made, rows
/// already there, failures, and problems left for later or backed off.
typedef Resolved = ({
  int resolved,
  int fetched,
  int already,
  int failed,
  int deferred,
  int backedOff,
});

const Resolved _nothing = (
  resolved: 0,
  fetched: 0,
  already: 0,
  failed: 0,
  deferred: 0,
  backedOff: 0,
);

/// Problem to the time, in Unix seconds, of its last unresolved answer.
Map<String, double> loadUnresolved(String path) => {
  for (final MapEntry(:key, :value) in (readJsonObject(path) ?? {}).entries)
    if (value is num) key: value.toDouble(),
};

/// Writes the marks; false, with a line in the log, when it cannot.
bool saveUnresolved(String path, Map<String, double> marks) {
  try {
    File(path).parent.createSync(recursive: true);
    writeAtomically(path, plainJson(marks));
  } on FileSystemException catch (error) {
    guardLog('could not write the unresolved-difficulty marks: $error');
    return false;
  }
  return true;
}

/// Whether [slug] was answered unresolved less than a day before [now]. A mark
/// from the future does not count, or a clock set back would last for good.
bool isBackedOff(
  Map<String, double> marks,
  String slug, {
  required double now,
}) {
  final stamp = marks[slug];
  return stamp != null && now - stamp >= 0 && now - stamp < retrySeconds;
}

// The level, and whether LeetCode answered without a usable one; a failed
// request says nothing about the problem.
Future<({String? level, bool unresolved})> _fetchLevel(
  Post post,
  String slug,
) async {
  final answer = await post(difficultyQuery, slugVariables(slug));
  if (!answer.ok) {
    final transport = answer.transportError ?? '';
    final errors = answer.errors.join('; ');
    final why = transport.isNotEmpty
        ? transport
        : (errors.isNotEmpty ? errors : 'no data');
    guardLog('could not fetch the difficulty of $slug: $why');
    return (level: null, unresolved: false);
  }
  final level = questionOf(answer.data)?['difficulty'];
  if (level is String && difficultyWeights.containsKey(level)) {
    return (level: level, unresolved: false);
  }
  guardLog('no usable difficulty for $slug: $level');
  return (level: null, unresolved: true);
}

/// Writes a signed row for each of [slugs] that lacks a trusted one: from the
/// pool without a request, else from LeetCode, at most [maxFetch] times. A
/// failure leaves no row, so the credit counts as Easy until a later call.
Future<Resolved> resolveDifficulties(
  GuardFiles files,
  Iterable<String> slugs, {
  required Post post,
  required DateTime now,
  required HmacKey? key,
  int maxFetch = defaultMaxFetch,
}) async {
  final ledger = Ledger.load(files.difficulty, key);
  final have = trustedLevels(ledger);
  final unique = slugs.toSet();
  final wanted = [
    for (final slug in unique)
      if (!have.containsKey(slug)) slug,
  ];
  final marksPath = files.data('difficulty_unresolved.json');
  final pool = <String, String>{
    if (wanted.isNotEmpty)
      for (final problem
          in ProblemPool.load(files.pool, null)?.problems ?? const <Problem>[])
        problem.slug: problem.difficulty,
  };
  final marks = wanted.isEmpty ? <String, double>{} : loadUnresolved(marksPath);
  final seconds = now.microsecondsSinceEpoch / 1e6;
  final rows = <LedgerEntry>[];
  var fetched = 0;
  var failed = 0;
  var deferred = 0;
  var backedOff = 0;
  var marked = false;
  for (final slug in wanted) {
    var level = pool[slug];
    var source = 'pool';
    if (!difficultyWeights.containsKey(level)) {
      if (isBackedOff(marks, slug, now: seconds)) {
        backedOff++;
        continue;
      }
      if (fetched >= maxFetch) {
        deferred++;
        continue;
      }
      fetched++;
      final answer = await _fetchLevel(post, slug);
      if (answer.unresolved) {
        marks[slug] = seconds;
        marked = true;
      }
      level = answer.level;
      source = 'graphql';
    }
    if (level == null) {
      failed++;
      continue;
    }
    marked = marks.remove(slug) != null || marked;
    rows.add(difficultyRow(slug, level, now: now, key: key, source: source));
  }
  // Replaced, not appended: a forged row of the same id must give way.
  for (final row in rows) {
    ledger.entries[row.id] = row;
  }
  final saved = rows.isNotEmpty && ledger.save(files.difficulty);
  if (marked) saveUnresolved(marksPath, marks);
  return (
    resolved: saved ? rows.length : 0,
    fetched: fetched,
    already: unique.length - wanted.length,
    failed: failed + (saved ? 0 : rows.length),
    deferred: deferred,
    backedOff: backedOff,
  );
}

/// Prices what [probe] is about to credit, before the balance is worked out:
/// else a Medium solve would count as 1 until a later run.
Future<Resolved> resolveProbe(
  GuardFiles files,
  SolveProbe probe, {
  required Post post,
  required DateTime now,
  required HmacKey? key,
}) async {
  if (!probe.usable) return _nothing;
  return await resolveDifficulties(
    files,
    [for (final submission in probe.submissions) submission.slug],
    post: post,
    now: now,
    key: key,
  );
}
