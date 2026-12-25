import 'dart:convert';

import 'package:leetcode_guard/guard/history_queries.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:test/test.dart';

import 'golden.dart';

Answer _answer(Map<String, dynamic> one) => Answer(
  data: one['data'] as Map<String, dynamic>?,
  errors: List<String>.from(one['errors'] as List? ?? const []),
  transportError: one['transport'] as String?,
);

Map<String, Object> _row(HistoryRow row) => {
  'submission_id': row.submissionId,
  'status': row.status,
  'lang': row.lang,
  'at': row.at,
  'runtime': row.runtime,
  'memory': row.memory,
};

void main() {
  test('pages are read as Python reads them', () async {
    catchLog();
    for (final row in golden('history_pages')) {
      final one = row as Map<String, dynamic>;
      List<Object>? sent;
      final page = await fetchPage(
        (query, variables) async {
          sent = [query, variables];
          return _answer(one['answer'] as Map<String, dynamic>);
        },
        'two-sum',
        40,
      );
      expect(sent, one['sent']);
      expect(
        page == null
            ? null
            : {'rows': page.rows.map(_row).toList(), 'has_next': page.hasNext},
        one['page'],
        reason: jsonEncode(one['answer']),
      );
    }
  });

  test('details and failures are what Python makes of them', () async {
    catchLog();
    for (final row in golden('history_details')) {
      final one = row as Map<String, dynamic>;
      List<Object>? sent;
      final detail = await fetchDetail((query, variables) async {
        sent = [query, variables];
        return _answer(one['answer'] as Map<String, dynamic>);
      }, '0012');
      expect(sent, one['sent']);
      expect(
        detail == null
            ? null
            : {'code': detail.code, 'failure': detail.failure},
        one['detail'],
        reason: jsonEncode(one['answer']),
      );
      expect(
        detail == null
            ? null
            : jsonEncode(buildFailure('Wrong Answer', detail.failure)),
        one['built'] == null ? null : jsonEncode(one['built']),
      );
    }
  });
}
