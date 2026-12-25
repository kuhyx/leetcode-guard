import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('says what was solved, or that it is unknown, as Python does', () async {
    catchLog();
    for (final row in golden('client_probes').cast<Json>()) {
      final reason = '${row['status']} ${row['body']}';
      final read = await fetchRecentAc((query, variables) async {
        expect(query, recentAcQuery);
        expect(variables, {'username': 'kuhy', 'limit': 20});
        return Answer.read(row['status']! as int, row['body']! as String);
      }, 'kuhy');
      expect(read.usable, row['usable'], reason: reason);
      expect(read.reason, row['reason'], reason: reason);
      expect(
        [
          for (final one in read.submissions)
            [one.id, one.title, one.slug, one.timestamp, one.lang],
        ],
        row['solves'],
        reason: reason,
      );
    }
  });

  test('a wrong name is also said in the log', () async {
    final log = catchLog();
    final read = await fetchRecentAc(
      (_, _) async => const Answer(errors: ['That user does not exist.']),
      'nobody',
    );
    expect(read.usable, isFalse);
    expect(log.single, contains("username 'nobody' does not exist"));
  });
}
