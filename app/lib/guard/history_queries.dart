/// The submissions of one problem, their code and why they failed
/// (`_history_queries.py`, `_history_failure.py`).
///
/// For display only: nothing that mints, charges or unlocks may import this
/// library. Both questions need the session cookie.
library;

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';

/// Free-text fields of `submissionDetails` that explain a failure.
const detailTextFields = [
  'compileError',
  'runtimeError',
  'fullCodeOutput',
  'lastTestcase',
  'expectedOutput',
  'codeOutput',
  'stdOutput',
];

/// Test counts; stored only next to a `totalTestcases` above zero.
const detailCountFields = ['totalCorrect', 'totalTestcases'];

/// Longest stored text field in code points, the cut marker included.
const detailTextCap = 2000;

const _cut = '\n[...]';

/// The server's page; offsets advance by it.
const historyPageSize = 20;

const _list = 'questionSubmissionList';
const _detail = 'submissionDetails';

/// One page of a problem's submissions, newest first.
const historyListQuery = r'''

query submissionList($offset: Int!, $limit: Int!, $questionSlug: String!) {
  questionSubmissionList(offset: $offset, limit: $limit, questionSlug: $questionSlug) {
    hasNext
    submissions { id statusDisplay lang timestamp runtime memory }
  }
}
''';

/// The code of one submission and what failed.
final historyDetailQuery =
    r'query submissionDetails($submissionId: Int!) {'
    r' submissionDetails(submissionId: $submissionId) { code '
    '${[...detailTextFields, ...detailCountFields].join(' ')} }'
    ' }';

/// The filled failure fields of one `submissionDetails` object.
Map<String, Object> parseFailure(Json payload) {
  final found = <String, Object>{};
  for (final key in detailTextFields) {
    if (payload[key] case final String text when text.isNotEmpty) {
      found[key] = text;
    }
  }
  if (payload['totalTestcases'] case final int total when total > 0) {
    if (payload['totalCorrect'] case final int correct) {
      found['totalCorrect'] = correct;
    }
    found['totalTestcases'] = total;
  }
  return found;
}

/// The `failure` object of a row: [kind] first, long text cut.
///
/// [kind] alone (nothing filled) still marks the row as read.
Json buildFailure(String kind, Map<String, Object> fields) {
  final failure = <String, dynamic>{'kind': kind};
  var cut = false;
  for (final MapEntry(:key, :value) in fields.entries) {
    failure[key] = value;
    if (value is String && value.runes.length > detailTextCap) {
      final kept = value.runes.take(detailTextCap - _cut.length);
      failure[key] = '${String.fromCharCodes(kept)}$_cut';
      cut = true;
    }
  }
  if (cut) failure['truncated'] = true;
  return failure;
}

/// One `submissionDetails` read.
class Detail {
  /// The [code] and the filled [failure] fields.
  const new(this.code, this.failure);

  /// Null when LeetCode answered without code.
  final String? code;

  /// What [parseFailure] found; may be empty.
  final Map<String, Object> failure;
}

/// One submission on a problem, any status.
class HistoryRow {
  /// What one row of the list says.
  const new({
    required this.submissionId,
    required this.status,
    required this.lang,
    required this.at,
    required this.runtime,
    required this.memory,
  });

  /// LeetCode's number for it, as digits.
  final String submissionId;

  /// `Accepted`, `Wrong Answer` and so on.
  final String status;

  /// The language, or empty.
  final String lang;

  /// Unix seconds.
  final int at;

  /// As LeetCode words it, or empty.
  final String runtime;

  /// As LeetCode words it, or empty.
  final String memory;
}

/// One page of the list, newest first.
class HistoryPage {
  /// The [rows], and whether another page follows.
  const new(this.rows, {required this.hasNext});

  /// The rows that could be read.
  final List<HistoryRow> rows;

  /// Whether LeetCode has older ones.
  final bool hasNext;
}

/// The object under [field], or null after logging why it cannot be read.
Json? _payload(Answer answer, String field) {
  final String reason;
  if (answer.transportError case final error?) {
    reason = 'cannot reach LeetCode: $error';
  } else if (answer.errors.isNotEmpty) {
    reason = 'LeetCode rejected the query: ${answer.errors.join('; ')}';
  } else {
    if (answer.data?[field] case final Json found) return found;
    reason = 'HTTP 200 with no payload (expired session or rate limit)';
  }
  guardLog('$field could not be checked: $reason');
  return null;
}

/// One page of the submissions of [slug]. Null is "could not check", never
/// "no submissions". Broken rows are dropped and logged.
Future<HistoryPage?> fetchPage(Post post, String slug, int offset) async {
  final found = _payload(
    await post(historyListQuery, {
      'offset': offset,
      'limit': historyPageSize,
      'questionSlug': slug,
    }),
    _list,
  );
  if (found == null) return null;
  final raw = found['submissions'];
  if (raw is! List<Object?>) {
    guardLog('$_list: no submissions list for $slug');
    return null;
  }
  final rows = [for (final item in raw) ?_row(item)];
  if (rows.length != raw.length) {
    guardLog('$_list: dropped ${raw.length - rows.length} malformed row(s)');
  }
  return HistoryPage(rows, hasNext: found['hasNext'] == true);
}

/// The code and failure of one submission, or null when they cannot be read.
Future<Detail?> fetchDetail(Post post, String submissionId) async {
  final found = _payload(
    await post(historyDetailQuery, {'submissionId': int.parse(submissionId)}),
    _detail,
  );
  if (found == null) return null;
  final code = found['code'];
  return Detail(code is String ? code : null, parseFailure(found));
}

final _digits = RegExp(r'^[0-9]+$');

/// One row, or null when its id, status or timestamp is off.
HistoryRow? _row(Object? item) {
  if (item is! Json) return null;
  String text(String key) => switch (item[key]) {
    final String value => value,
    _ => '',
  };
  final id = text('id');
  final status = text('statusDisplay');
  final stamp = text('timestamp');
  if (!_digits.hasMatch(id) || status.isEmpty) return null;
  // Too long for an int counts as broken, so it cannot throw later.
  final at = _digits.hasMatch(stamp) ? int.tryParse(stamp) : null;
  if (at == null || int.tryParse(id) == null) return null;
  return HistoryRow(
    submissionId: id,
    status: status,
    lang: text('lang'),
    at: at,
    runtime: text('runtime'),
    memory: text('memory'),
  );
}
