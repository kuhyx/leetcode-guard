/// Asks LeetCode, from inside its own page, what was solved lately.
///
/// The page is logged in, so the app needs no password and no cookie of its
/// own. The answer has two values, as `_submissions.py` has on the PC:
/// LeetCode answers a dead session with HTTP 200 and nulls, and that is
/// "cannot check", never "not solved".
library;

import 'dart:convert';

/// The channel the page answers on.
const kSolveChannel = 'LeetGuardSolves';

/// Runs in the page; posts one JSON text to [kSolveChannel] each time.
///
/// `recentAcSubmissionList` is the query the PC uses (`_queries.py`); LeetCode
/// caps it at 20 rows. Any failure posts `null`.
const kSolveProbe =
    '''
(async () => {
  const ask = async (query, variables) => {
    const csrf = (document.cookie.match(/csrftoken=([^;]+)/) || [])[1] || '';
    const reply = await fetch('/graphql/', {
      method: 'POST',
      credentials: 'include',
      headers: {'content-type': 'application/json', 'x-csrftoken': csrf},
      body: JSON.stringify({query, variables}),
    });
    return (await reply.json()).data;
  };
  let rows = null;
  try {
    const who = (await ask('{ userStatus { isSignedIn username } }', {}))
      .userStatus;
    if (who.isSignedIn) {
      rows = (await ask(
        'query r(\$u: String!) { ' +
          'recentAcSubmissionList(username: \$u, limit: 20) { id } }',
        {u: who.username},
      )).recentAcSubmissionList;
    }
  } catch (_) {}
  $kSolveChannel.postMessage(JSON.stringify(rows));
})();
''';

/// The ids in the page's [message], or null when it could not check.
Set<String>? solvedIds(String message) {
  final Object? rows;
  try {
    rows = jsonDecode(message);
  } on FormatException {
    return null;
  }
  if (rows is! List<Object?>) return null;
  final ids = <String>{};
  for (final row in rows) {
    // One row of another shape makes the whole answer unknown: a half-read
    // list would later show the missing row as a new solve.
    if (row case {'id': final String id}) {
      ids.add(id);
    } else {
      return null;
    }
  }
  return ids;
}
