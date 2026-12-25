import 'dart:io';

import 'package:leetcode_guard/guard/coach/relay_examples.dart';
import 'package:leetcode_guard/guard/coach/relay_runcode.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

const statement = 'Input: a = 1\nOutput: 1\n## Starter code\nfunction f(a) {}';

void main() {
  final row = golden('coach_relay_runcode').single as Map<String, dynamic>;

  test('the harness is that of Python', () {
    catchLog();
    final (name, found) = parseExamples(row['statement'] as String);
    expect(harness('a\u2028 ż "{name}"', name!, found, 'M'), row['harness']);
  });

  test('the real node answers as for Python', () async {
    catchLog();
    for (final want in (row['runs'] as List).cast<Map<String, dynamic>>()) {
      final code = want['code'] as String;
      final got = await runCode(
        code,
        want['statement'] as String,
        timeout: Duration(seconds: code.contains('for (;;) {}') ? 1 : 20),
      );
      expect(got, want['out'], reason: code);
    }
  }, timeout: const Timeout(Duration(seconds: 50)));

  test('argv, folder and output marks', () async {
    final seen = <String>[];
    final got = await runCode(
      'x',
      statement,
      node: '/n',
      runner: (argv, cwd, timeout) async {
        seen.addAll(argv);
        expect(timeout, runTimeout);
        final script = File('$cwd/run.js').readAsStringSync();
        final mark = RegExp('__mark = "([0-9a-f]{32})"').firstMatch(script)![1];
        return 'noise ok\n$mark 1 bad 2\n$mark x ok 2\n$mark 1\n'
                '$mark 1 ok 1\n'
            .codeUnits;
      },
    );
    expect(got['examples'], [
      {'n': 1, 'ok': true, 'expected': '1', 'got': '1'},
    ]);
    final tmp = seen[2].split('=').last;
    expect(seen, [
      '/n',
      '--permission',
      '--allow-fs-read=$tmp',
      '--max-old-space-size=128',
      '$tmp/run.js',
    ]);
    expect(Directory(tmp).existsSync(), isFalse);
  });

  test('a missing node is told apart', () async {
    catchLog();
    final got = await runCode('x', statement, node: '/no/node');
    expect(got, {'examples': <Object>[], 'error': 'node_missing'});
  });

  test('which node', () {
    final home = tempHome().home;
    put('$home/node', 'x');
    expect(nodeBin({nodeEnv: '/a'}), '/a');
    expect(nodeBin({'PATH': '/nowhere::$home'}), defaultNode);
    Process.runSync('chmod', ['+x', '$home/node']);
    expect(nodeBin({nodeEnv: '', 'PATH': home}), '$home/node');
    expect(nodeBin({}), defaultNode);
    expect(nodeBin(), isNotEmpty);
  });
}
