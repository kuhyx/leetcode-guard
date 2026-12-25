import 'dart:io';

import 'package:leetcode_guard/guard/coach/cluster_cli.dart';
import 'package:leetcode_guard/guard/coach/problem_history.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

final _now = DateTime(2026, 12, 25, 12);
final _stamp = RegExp('"ts": "20[^"]*"');

Map<String, String> _sessions(String folder) {
  if (!Directory(folder).existsSync()) return {};
  return {
    for (final file in Directory(folder).listSync().whereType<File>())
      file.uri.pathSegments.last.replaceFirst(Day.local(_now).key, 'TODAY'):
          file.readAsStringSync().replaceAll(_stamp, '"ts": "TS"'),
  };
}

void main() {
  setUp(catchLog);

  test('the commands answer, start and write as Python does', () async {
    for (final row in golden('coach_cluster_cli').cast<Json>()) {
      final home = tempHome().home;
      for (final MapEntry(:key, :value) in (row['files']! as Json).entries) {
        put('$home/$key', value! as String);
      }
      final logs = SessionLogs('$home/sessions', clock: () => _now);
      final started = <Object?>[];
      final asked = <String>[];
      for (final run in (row['runs']! as List<Object?>).cast<Json>()) {
        final out = StringBuffer();
        final err = StringBuffer();
        final code = await clusterMain(
          (run['argv']! as List<Object?>).cast<String>(),
          start: (words, cluster) async {
            started.add([words, cluster]);
            if (row['postmortem'] == true) {
              appendEvent(logs, words.first, {'event': 'postmortem'});
            }
            return 7;
          },
          accepted: (slug) async {
            asked.add(slug);
            return (row['accepted']! as List<Object?>).contains(slug);
          },
          logs: logs,
          clusters: '$home/clusters.json',
          out: out,
          err: err,
        );
        final reason = '${run['argv']} ${row['files']}';
        expect(code, run['code'], reason: reason);
        expect('$out', run['out'], reason: reason);
        expect('$err', run['err'], reason: reason);
        expect(_sessions(logs.folder), run['after'], reason: reason);
      }
      expect(started, row['started']);
      expect(asked, row['asked']);
    }
  });

  test('the live check serves a problem it cannot ask about', () async {
    final files = tempHome();
    final yes = acceptedOnLeetCode(files, solved: (_, _) async => {'two-sum'});
    expect(await yes('two-sum'), isTrue);
    expect(await yes('other'), isFalse);
    final broken = acceptedOnLeetCode(
      files,
      solved: (_, _) async => throw StateError('offline'),
    );
    expect(await broken('two-sum'), isFalse);
  });

  test('a session file that cannot be read is skipped', () {
    final home = tempHome().home;
    File('$home/2026-12-01-two-sum.jsonl').writeAsBytesSync([0xff, 0x0a]);
    put('$home/2026-12-02-two-sum.jsonl', '{"event": "code"}\n{"event": 1}\n');
    expect(problemHistory(home, 'two-sum').started, isTrue);
    expect(countEvents(home, 'two-sum', 'code'), 1);
    expect(countEvents('$home/none', 'two-sum', 'code'), 0);
  });
}
