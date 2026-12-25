/// Asks LeetCode which of the problems about to be shown are already solved
/// (`_live_solved.py`, `_pool_verify.py`).
///
/// The stored pool is up to a week old, so only it could offer a solved one.
library;

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/queries.dart';

/// The status LeetCode gives an accepted problem.
const solvedStatus = 'ac';

/// What a live check established, and how much of it it managed.
class LiveSolved {
  /// A result; with nothing given, nothing was asked.
  const new({
    this.solved = const {},
    this.checked = 0,
    this.recognised = 0,
    this.attempted = 0,
  });

  /// Slugs LeetCode confirmed as accepted. Positive evidence only.
  final Set<String> solved;

  /// How many problems got an answer that could be read.
  final int checked;

  /// How many of those had a status. A never-tried problem has none.
  final int recognised;

  /// How many problems were asked about.
  final int attempted;

  /// Whether every problem asked about answered.
  bool get complete => checked == attempted;

  /// Whether anything was learned. Not "some status came back": problems
  /// never opened have none even when signed in.
  bool get signedIn => checked > 0;
}

/// The status in one answer. Null for broken and for signed out alike, since
/// neither says whether the problem is solved.
String? parseStatus(Object? data) => switch (questionOf(data)) {
  {'status': final String status} when status.isNotEmpty => status,
  _ => null,
};

/// Asks about each of [slugs], one request each. A failed one is left
/// unchecked, so that what the ledger says about it stands.
Future<LiveSolved> checkSolved(Post post, Iterable<String> slugs) async {
  final wanted = slugs.toList();
  final solved = <String>{};
  var checked = 0;
  var recognised = 0;
  for (final slug in wanted) {
    final answer = await post(statusQuery, slugVariables(slug));
    if (answer.transportError case final error?) {
      guardLog('live solved-check for $slug failed: $error');
    } else if (answer.errors.isNotEmpty) {
      guardLog(
        'live solved-check for $slug rejected: ${answer.errors.join('; ')}',
      );
    } else if (questionOf(answer.data) != null) {
      checked++;
      final status = parseStatus(answer.data);
      if (status != null) recognised++;
      if (status == solvedStatus) solved.add(slug);
    }
  }
  if (wanted.isNotEmpty && checked == 0) {
    guardLog(
      'live solved-check learned nothing about ${wanted.length} problems -- '
      'LeetCode is unreachable or rate-limiting; falling back to the ledger',
    );
  }
  return LiveSolved(
    solved: solved,
    checked: checked,
    recognised: recognised,
    attempted: wanted.length,
  );
}

/// Drops the problems LeetCode says are solved from the first [limit] of
/// [ranked], filling the gaps from further down. Without [post] nothing is
/// asked. Once a whole batch stays unanswered, the rest is kept as ranked.
Future<(List<Problem>, LiveSolved)> verifyLive(
  List<Problem> ranked, {
  required Post? post,
  required int limit,
}) async {
  if (post == null || ranked.isEmpty) return (ranked, const LiveSolved());
  final kept = <Problem>[];
  final solved = <String>{};
  var checked = 0;
  var attempted = 0;
  var next = 0;
  while (next < ranked.length && kept.length < limit) {
    final batch = ranked.skip(next).take(limit - kept.length).toList();
    next += batch.length;
    final found = await checkSolved(post, [for (final one in batch) one.slug]);
    solved.addAll(found.solved);
    checked += found.checked;
    attempted += found.attempted;
    kept.addAll(batch.where((one) => !found.solved.contains(one.slug)));
    if (!found.signedIn) break;
  }
  return (
    [...kept, ...ranked.skip(next)],
    LiveSolved(solved: solved, checked: checked, attempted: attempted),
  );
}

/// What the live check established, in words; null when nothing was asked.
String? liveNote(LiveSolved found) {
  if (found.attempted == 0) return null;
  if (!found.signedIn) {
    return 'Could not reach LeetCode to check solved-state just now -- showing '
        'what the local ledger knows.';
  }
  if (found.solved.isNotEmpty) {
    final count = found.solved.length;
    return 'Checked with LeetCode just now: dropped $count '
        'problem${count == 1 ? '' : 's'} already solved.';
  }
  return 'Checked with LeetCode just now: none of these are solved yet.';
}
