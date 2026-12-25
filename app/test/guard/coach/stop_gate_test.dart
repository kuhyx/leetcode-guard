import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/stop_gate.dart';
import 'package:test/test.dart';

import '../golden.dart';

const Map<String, Object> _box = {
  'entries': [
    {
      'name': 'Hash Map',
      'aliases': ['dictionary'],
      'properties': ['lookup'],
    },
  ],
  'properties': {'lookup': 'find by key'},
};

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('stop_gate'));
  tearDown(() => root.deleteSync(recursive: true));

  test('answers every event as Python does', () {
    final rows = golden('coach_stop_gate').cast<Map<String, Object?>>();
    expect(rows, isNotEmpty);
    final box = File('${root.path}/box.json')
      ..writeAsStringSync(jsonEncode(_box));
    for (final (n, row) in rows.indexed) {
      final state = Directory('${root.path}/$n/state')
        ..createSync(recursive: true);
      final transcript = File('${root.path}/$n/t.jsonl')
        ..writeAsStringSync('${(row['lines']! as List).join('\n')}\n');
      final stdin = row['stdin']! as String;
      final counted = (row['counted']! as Map).cast<String, String>();
      if (row['blocks'] case final String blocks) {
        File('${state.path}/${counted.keys.single}').writeAsStringSync(blocks);
      }
      // The REPL's log: a `code` event when the row says code was seen.
      var log = row['log'] as String?;
      if (log != null && log.isNotEmpty) {
        log = '${root.path}/$n/log.jsonl';
        File(log).writeAsStringSync(
          row['code']! as bool ? '{"event": "code"}\n' : '{}\n',
        );
      }
      final gate = StopGate(
        skillFolders: const ['/h/.claude/skills/leetcode', '/h/pkg'],
        stateFolder: state.path,
        toolboxPath: box.path,
        log: log,
      );
      final out = StringBuffer();
      final code = gate.run(
        utf8.encode(stdin.replaceAll('@T', transcript.path)),
        out: out,
      );
      final reason = 'row $n: $stdin';
      expect(code, row['exit'], reason: reason);
      expect('$out', row['out'], reason: reason);
      expect(
        {
          for (final file in state.listSync().cast<File>())
            file.uri.pathSegments.last: file.readAsStringSync(),
        },
        counted,
        reason: reason,
      );
    }
  });

  test('takes its folders from the environment', () {
    final gate = StopGate.of(
      const {'HOME': '/h', 'LEETCODE_COACH_LOG': '/l'},
      packageFolder: '/pkg',
      toolboxPath: '/box',
    );
    expect(gate.skillFolders, ['/h/.claude/skills/leetcode', '/pkg']);
    expect(gate.stateFolder, '/h/.claude/state/leetcode');
    expect(gate.log, '/l');
  });
}
