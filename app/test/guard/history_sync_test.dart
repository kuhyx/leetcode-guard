import 'dart:io';

import 'package:leetcode_guard/guard/history_store.dart';
import 'package:leetcode_guard/guard/history_sync.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('each run asks and writes what Python does', () async {
    catchLog();
    for (final row in golden('history_sync')) {
      final one = row as Map<String, dynamic>;
      final scene = one['scene'] as Map<String, dynamic>;
      final files = tempHome();
      if (scene['attempts'] case final String text) {
        put(files.data('attempts.json'), text);
      }
      if (scene['ledger'] case final String text) put(files.ledger, text);
      final mirrors = scene['mirrors'] as Map<String, dynamic>? ?? {};
      for (final MapEntry(:key, :value) in mirrors.entries) {
        put(historyPath(files, key), value as String);
      }
      final sent = <Object>[];
      final line = await historyLine(files, (query, variables) async {
        sent.add(variables);
        if (variables.containsKey('questionSlug')) {
          return Answer(data: scene['page'] as Map<String, dynamic>?);
        }
        final unread = const [2, 6].contains(variables['submissionId']);
        return Answer(
          data: unread
              ? null
              : {
                  'submissionDetails': {'code': 'a', 'runtimeError': 'boom'},
                },
        );
      }, now: DateTime.fromMillisecondsSinceEpoch(1798113600750));
      final reason = '$scene';
      expect(line, one['line'], reason: reason);
      expect(sent, one['sent'], reason: reason);
      final folder = Directory(files.data('history'));
      expect(
        {
          if (folder.existsSync())
            for (final file in folder.listSync().whereType<File>())
              file.uri.pathSegments.last: file.readAsStringSync(),
        },
        one['saved'],
        reason: reason,
      );
    }
  });
}
