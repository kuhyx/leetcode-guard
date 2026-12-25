/// Every recent submission of a user, not only the accepted ones
/// (`_attempt_queries.py`).
///
/// For display only, like the file it feeds: nothing that decides may import
/// this library.
library;

import 'package:leetcode_guard/guard/attempt_model.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';

/// The server's own cap on one page.
const recentSubmissionsLimit = 20;

const _field = 'recentSubmissionList';

/// A public profile's latest submissions, every status; no sign-in needed.
const recentSubmissionsQuery = r'''

query recentSubmissions($username: String!, $limit: Int!) {
  recentSubmissionList(username: $username, limit: $limit) {
    id
    lang
    statusDisplay
    timestamp
    title
    titleSlug
  }
}
''';

/// The latest submissions of [username].
///
/// An empty list is an answer: nothing was submitted. Null is "could not
/// check", and must not be read as no attempts; the log says why.
Future<List<SubmissionRow>?> fetchRecentSubmissions(
  Post post,
  String username,
) async {
  final answer = await post(recentSubmissionsQuery, {
    'username': username,
    'limit': recentSubmissionsLimit,
  });
  final String reason;
  if (answer.transportError case final error?) {
    reason = 'cannot reach LeetCode: $error';
  } else if (answer.errors.isNotEmpty) {
    reason = 'LeetCode rejected the query: ${answer.errors.join('; ')}';
  } else {
    switch (answer.data?[_field]) {
      case final List<Object?> rows:
        final found = [for (final row in rows) ?_row(row)];
        if (found.length != rows.length) {
          guardLog(
            '$_field: dropped ${rows.length - found.length} malformed row(s) '
            'of ${rows.length}',
          );
        }
        return found;
      case null:
        reason = 'HTTP 200 with no list (expired session or rate limit)';
      case final other:
        reason = 'a ${other.runtimeType} where the list belongs';
    }
  }
  guardLog('$_field could not be checked: $reason');
  return null;
}

/// One row, or null when any field is off.
SubmissionRow? _row(Object? row) {
  if (row case {
    'id': final Object rawId,
    'titleSlug': final String slug,
    'statusDisplay': final String status,
    'timestamp': final Object rawAt,
  }) {
    final id = switch (rawId) {
      final int number => '$number',
      final String text => text,
      _ => '',
    };
    // LeetCode sends the seconds as a string; only ASCII digits count.
    final at = switch (rawAt) {
      final int number => number,
      final String text when RegExp(r'^[0-9]+$').hasMatch(text) => int.tryParse(
        text,
      ),
      _ => null,
    };
    if (id.isEmpty || slug.isEmpty || status.isEmpty || at == null) return null;
    return (id: id, slug: slug, status: status, at: at);
  }
  return null;
}
