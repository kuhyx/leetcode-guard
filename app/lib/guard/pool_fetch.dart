/// Pages the whole problem list out of LeetCode (`_pool_fetch.py`), and says
/// what there is to say about a list that is not fresh (`_pool_notes.py`).
///
/// A part of the list is still worth showing, so a failed page ends the fetch
/// with what there is and a sentence about why.
library;

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/queries.dart';

/// Rows asked for per page; LeetCode sends no more than this.
const poolPageSize = 100;

/// Where a pager that does not end is stopped.
const poolMaxPages = 60;

const _secondsPerDay = 86400;

/// What one fetch of the list brought.
class PoolFetch {
  /// A fetch that ended for [reason].
  const new({
    required this.problems,
    required this.total,
    required this.complete,
    required this.reason,
  });

  /// Every problem that could be read, as LeetCode ordered them.
  final List<Problem> problems;

  /// How many LeetCode said there are, if it ever said.
  final int? total;

  /// Whether all of them came.
  final bool complete;

  /// A sentence, on success too.
  final String reason;
}

/// Gets every problem through [post], one page after the other.
Future<PoolFetch> fetchPool(
  Post post, {
  int pageSize = poolPageSize,
  int maxPages = poolMaxPages,
}) async {
  final problems = <Problem>[];
  int? total;
  PoolFetch done(String reason) => PoolFetch(
    problems: problems,
    total: total,
    complete: true,
    reason: reason,
  );
  PoolFetch partial(String reason) {
    guardLog('$reason (kept ${problems.length} problems)');
    return PoolFetch(
      problems: problems,
      total: total,
      complete: false,
      reason: reason,
    );
  }

  var skip = 0;
  for (var page = 0; page < maxPages; page++) {
    final answer = await post(
      poolQuery,
      poolVariables(skip: skip, limit: pageSize),
    );
    if (answer.transportError case final error?) {
      return partial('pool fetch stopped: $error');
    }
    if (answer.errors.isNotEmpty) {
      return partial('pool fetch rejected: ${answer.errors.join('; ')}');
    }
    final data = answer.data;
    if (data == null) {
      return partial(
        'pool fetch got HTTP 200 with no data (expired session or rate limit)',
      );
    }
    final list = data['problemsetQuestionList'];
    if (list case {'total': final int advertised}) total = advertised;
    final rows = switch (list) {
      {'questions': final List<Object?> rows} => rows,
      _ => const <Object?>[],
    };
    if (rows.isEmpty) return done('reached the end of the problem set');
    problems.addAll([for (final row in rows) ?Problem.parse(row)]);
    // By what came, not by what was asked for: LeetCode cuts a page short
    // without saying so.
    skip += rows.length;
    if (total case final all? when skip >= all) {
      return done('fetched all ${problems.length} problems');
    }
  }
  guardLog(
    'pool fetch hit the $maxPages-page guard with ${problems.length} problems',
  );
  return partial('pool fetch hit the $maxPages-page guard');
}

/// How old the list is that is shown instead of a new one, in days.
String staleNote(ProblemPool cached, {required double now}) {
  final age = now - cached.fetchedAt;
  // Floor division as Python does it.
  final whole = ((age - age % _secondsPerDay) / _secondsPerDay).round();
  final days = whole > 0 ? whole : 0;
  return 'Showing a cached problem list last refreshed $days '
      'day${days == 1 ? '' : 's'} ago (LeetCode is unreachable).';
}

/// What the local filter hides. "At least", since the ledger only knows the
/// solves it saw.
String ledgerNote(int count) =>
    'Hiding at least $count problem${count == 1 ? '' : 's'} already solved on '
    'this device, from the local ledger.';

/// That the list could not be fetched, and why.
String refreshFailedNote(String reason) =>
    'Could not refresh the problem list: $reason.';
