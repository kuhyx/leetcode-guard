/// Asks the real LeetCode whether its answers still are what our tests
/// claim. The tests answer from fixtures, and a fixture can only repeat what
/// its author believed: on 2026-08-14 that belief was wrong, and the tests
/// passed while the lock shipped the error.
///
/// Ends with 1 only when LeetCode itself has changed. No network, a dead
/// cookie or a rate limit is "could not check": said aloud, and 0.
///
/// Run it with `scripts/leetcode_shapes.sh`.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/attempt_queries.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/live_solved.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Free Hard problems kuhy has not opened. Hard on purpose: the guard serves
/// easier ones, so an Easy slug here gets solved sooner or later.
const _neverTried = [
  'median-of-two-sorted-arrays',
  'regular-expression-matching',
];

/// The keys of one submission row, exactly.
const _rowKeys = {
  'id',
  'lang',
  'statusDisplay',
  'timestamp',
  'title',
  'titleSlug',
};

/// The checks that failed so far.
final _failed = <String>[];

void _check(String label, {required bool passed}) {
  if (!passed) _failed.add(label);
  stdout.writeln('  [${passed ? 'PASS' : 'FAIL'}] $label');
}

/// One problem's status. Null means "never tried", and must not be confused
/// with a session that has ended.
Future<void> _solvedStatus(Post post, Set<String> solved) async {
  stdout.writeln('The status of a problem:');
  if (solved.isEmpty) {
    stdout.writeln('  SKIP: the ledger has no solved problem to ask about.');
    return;
  }
  final known = (solved.toList()..sort()).first;
  final answer = await post(statusQuery, slugVariables(known));
  final status = parseStatus(answer.data);
  if (status == null) {
    stdout.writeln(
      '  SKIP: no status for $known, which the ledger has as solved: the '
      'session has ended or LeetCode is out of reach. '
      'Run: leetcode-guard --login',
    );
    return;
  }
  _check(
    'a solved problem has "$solvedStatus" ($known: $status)',
    passed: status == solvedStatus,
  );

  final sweep = await checkSolved(post, _neverTried);
  if (sweep.checked < sweep.attempted) {
    stdout.writeln('  SKIP: LeetCode stopped answering part of the way.');
    return;
  }
  _check(
    'a problem never tried has no status, not "notac" '
    '(${_neverTried.join(', ')})',
    passed: sweep.recognised == 0,
  );
  _check('only such problems still count as signed in', passed: sweep.signedIn);
  _check('none of them counts as solved', passed: sweep.solved.isEmpty);
  final found = await checkSolved(post, [known]);
  _check(
    'the solved one is found by the same sweep',
    passed: found.solved.contains(known),
  );
}

/// The list of recent submissions. It is public, so no cookie matters.
Future<void> _recentSubmissions(Post post, String username) async {
  stdout.writeln('The recent submissions:');
  final answer = await post(recentSubmissionsQuery, {
    'username': username,
    'limit': recentSubmissionsLimit,
  });
  final rows = answer.data?['recentSubmissionList'];
  if (answer.transportError != null ||
      answer.errors.isNotEmpty ||
      rows is! List<Object?>) {
    stdout.writeln('  SKIP: no list came back (network or rate limit).');
    return;
  }
  if (rows.isEmpty) {
    stdout.writeln('  SKIP: the list is empty, so there is no row to look at.');
    return;
  }
  bool every(bool Function(Map<Object?, Object?> row) test) =>
      rows.every((row) => row is Map<Object?, Object?> && test(row));
  _check(
    'every row has exactly the keys ${_rowKeys.join(', ')}',
    passed: every(
      (row) => row.length == _rowKeys.length && _rowKeys.every(row.containsKey),
    ),
  );
  _check(
    'every timestamp is a string of digits',
    passed: every(
      (row) => switch (row['timestamp']) {
        final String at => RegExp(r'^[0-9]+$').hasMatch(at),
        _ => false,
      },
    ),
  );
  _check(
    'every statusDisplay is a text',
    passed: every(
      (row) => switch (row['statusDisplay']) {
        final String status => status.isNotEmpty,
        _ => false,
      },
    ),
  );
  _check(
    'at most $recentSubmissionsLimit rows (${rows.length})',
    passed: rows.length <= recentSubmissionsLimit,
  );
  final kept = await fetchRecentSubmissions((_, _) async => answer, username);
  _check('our reader keeps every row', passed: kept?.length == rows.length);
}

Future<void> main() async {
  final files = GuardFiles.real();
  final client = openLeetCode(files);
  final ledger = Ledger.load(files.ledger, HmacKey.read());
  await _solvedStatus(client.post, ledger.solvedSlugs);
  await _recentSubmissions(client.post, client.username);
  if (_failed.isEmpty) return;
  stdout.writeln(
    '\n${_failed.length} failed: LeetCode has changed, or a problem in '
    '_neverTried was solved since. Find out which before changing any code.',
  );
  exitCode = 1;
}
