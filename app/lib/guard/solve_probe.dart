/// What someone solved lately, or that nobody can say (`_submissions.py`).
///
/// LeetCode answers an old session or too many questions with HTTP 200 and
/// nothing in it. Taking that for "nothing solved" would be a lock that never
/// opens, so only an empty list means that; no list means "unknown".
library;

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:leetcode_guard/guard/submission.dart';

/// The answer to "what has this user solved lately?".
class SolveProbe {
  /// What LeetCode said: [submissions], maybe none.
  const new known(this.submissions, this.reason) : usable = true;

  /// LeetCode could not be asked. Never the same as "not solved".
  const new unknown(this.reason) : submissions = const [], usable = false;

  /// Whether [submissions] is the truth.
  final bool usable;

  /// The accepted answers, 20 at most.
  final List<AcSubmission> submissions;

  /// A sentence about it, for the lock.
  final String reason;
}

/// Asks LeetCode what [username] solved lately. This needs no sign-in, so an
/// old session never stands in the way of an unlock.
Future<SolveProbe> fetchRecentAc(Post post, String username) async {
  final answer = await post(recentAcQuery, recentAcVariables(username));
  if (answer.transportError case final error?) {
    return SolveProbe.unknown('cannot reach LeetCode: $error');
  }
  if (answer.errors.isNotEmpty) {
    return SolveProbe.unknown(_rejection(answer.errors, username));
  }
  final data = answer.data;
  if (data == null) {
    return const SolveProbe.unknown(
      'LeetCode returned HTTP 200 with no data (expired session or rate limit)',
    );
  }
  switch (data['recentAcSubmissionList']) {
    case null:
      return const SolveProbe.unknown(
        'LeetCode returned no submission list (expired session or rate limit)',
      );
    case final List<Object?> rows:
      final read = [for (final row in rows) ?_submission(row)];
      final plural = read.length == 1 ? '' : 's';
      return SolveProbe.known(
        read,
        read.isEmpty
            ? 'no accepted submissions in the recent window'
            : '${read.length} recent accepted submission$plural',
      );
    case final other:
      final kind = switch (other) {
        Json() => 'dict',
        String() => 'str',
        bool() => 'bool',
        int() => 'int',
        _ => 'float',
      };
      return SolveProbe.unknown(
        'LeetCode returned a $kind where the submission list belongs',
      );
  }
}

/// Why LeetCode refused. A wrong name never mends itself, so it is said in a
/// way that tells what to do.
String _rejection(List<String> errors, String username) {
  if (!errors.any((message) => message.contains('does not exist'))) {
    return 'LeetCode rejected the query: ${errors.join('; ')}';
  }
  guardLog(
    "LeetCode username '$username' does not exist -- fix the configured "
    'username or the gate can never unlock',
  );
  return "LeetCode says the username '$username' does not exist -- fix the "
      'configured username.';
}

/// One row; null, with a line in the log, when it is of no use. The other
/// rows still count.
AcSubmission? _submission(Object? row) {
  if (row case {'id': final Object id, 'titleSlug': final String slug}
      when slug.isNotEmpty) {
    final time = switch (row['timestamp']) {
      final int seconds => seconds,
      final String text => int.tryParse(text, radix: 10),
      _ => null,
    };
    if (time != null) {
      return AcSubmission(
        id: '$id',
        title: '${row['title'] ?? slug}',
        slug: slug,
        timestamp: time,
        lang: '${row['lang'] ?? ''}',
      );
    }
  }
  guardLog('an unusable submission is left out: $row');
  return null;
}
