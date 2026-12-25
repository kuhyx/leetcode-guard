import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/claude_cli.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

/// A `claude` that runs [body] in a shell, as the environment of a call.
Map<String, String> _claude(String body) {
  final home = tempHome().home;
  final path = '$home/claude';
  put(path, '#!/bin/sh\n$body\n');
  Process.runSync('chmod', ['755', path]);
  return {
    'HOME': Directory(home).resolveSymbolicLinksSync(),
    'PATH': '/usr/bin:/bin',
    'LEETCODE_CLAUDE_BIN': path,
  };
}

Duration? _duration(Object? seconds) =>
    seconds is num ? Duration(microseconds: (seconds * 1e6).round()) : null;

void main() {
  final rows = golden('coach_claude_cli').cast<Json>();

  test('writes a text as Python repr does', () {
    for (final row in rows.where((row) => row['kind'] == 'repr')) {
      expect(pythonRepr(row['text']! as String), row['repr']);
    }
  });

  test('sees a spent plan where Python does', () {
    for (final row in rows.where((row) => row['kind'] == 'limit')) {
      final reply = row['reply']! as Json;
      expect(isLimitHit(reply), row['hit'], reason: '$reply');
    }
  });

  test('starts claude and reads its answer as Python does', () async {
    catchLog();
    for (final row in rows.where((row) => row['kind'] == 'ask')) {
      final seen = row['seen']! as Json;
      final reply = await askClaude(
        (row['args']! as List).cast(),
        row['prompt']! as String,
        timeout: _duration(row['timeout']),
        env: (row['env']! as Json).cast(),
        inherited: (row['outer']! as Json).cast(),
        run: (program, arguments, {environment, cwd, timeout}) async {
          expect([program, ...arguments], seen['command']);
          expect(environment, seen['env']);
          expect(cwd, seen['cwd']);
          expect(timeout, _duration(seen['timeout']));
          final code = row['code']! as int;
          final err = row['err']! as String;
          if (row['out'] case final String out) {
            return (code: code, out: out, err: err);
          }
          if (err == 'timeout') throw TimeoutException(null, timeout);
          throw ProcessException(program, arguments, err, code);
        },
      );
      // As text: the order of the keys counts too.
      expect(
        jsonEncode(reply),
        jsonEncode(jsonDecode(row['reply']! as String)),
      );
    }
  });

  test('logs why there is no answer', () async {
    final log = catchLog();
    await askClaude([], 'p', inherited: {'PATH': '', 'HOME': '/'});
    Future<Finished> rubbish(
      String program,
      List<String> arguments, {
      Map<String, String>? environment,
      String? cwd,
      Duration? timeout,
    }) async => (code: 0, out: 'oops', err: '');
    expect(await askClaude([], 'p', run: rubbish), {'_stderr': ''});
    const missing = "[Errno 2] No such file or directory: 'claude'";
    expect(log, [
      'claude -p could not run: $missing',
      startsWith('claude -p printed something that is not JSON: '),
    ]);
  });

  test('looks the binary up per call', () {
    String? which(String name) => '/opt/$name';
    expect(claudeBin({}, which: which), '/opt/claude');
    expect(claudeBin({'LEETCODE_CLAUDE_BIN': ''}, which: which), '/opt/claude');
    expect(claudeBin({'LEETCODE_CLAUDE_BIN': 'x'}, which: which), 'x');
    expect(claudeBin({}, which: (_) => null), 'claude');
    final env = _claude('');
    expect(
      claudeBin({'PATH': '/nope:${env['HOME']}'}),
      '${env['HOME']}/claude',
    );
  });

  test('a real child: its input, environment, folder and output', () async {
    final env = _claude(r'''
read line && line="read $line"
printf '{"args": "%s", "in": "%s", "env": "%s %s %s",\r\n"cwd": "%s"}' \
  "$*" "$line" "$CLAUDE_TTY_FIX_OFF" "$A" "$LEETCODE_CLAUDE_BIN" "$PWD"
printf ' one\r\ntwo\rthree \n' >&2
exit 4''');
    final reply = await askClaude(
      ['--model', 'haiku'],
      'go on',
      timeout: const Duration(seconds: 30),
      env: {'A': 'b'},
      inherited: env,
    );
    expect(reply, {
      'args': '-p --model haiku --output-format json go on',
      'in': '',
      'env': '1 b ${env['LEETCODE_CLAUDE_BIN']}',
      'cwd': env['HOME'],
      '_stderr': 'one\ntwo\nthree',
      'result': '[claude exited 4]\none\ntwo\nthree',
    });
  });

  test('a real child that hangs is killed, its own children are not', () async {
    catchLog();
    final env = _claude(r'''
sleep 4 &
echo "$$ $!" > "$HOME/pids"
echo '{"result": "half"}'
exec sleep 5''');
    final watch = Stopwatch()..start();
    final reply = await askClaude(
      [],
      'p',
      timeout: const Duration(milliseconds: 700),
      inherited: env,
    );
    expect(watch.elapsedMilliseconds, inInclusiveRange(650, 3500));
    final command =
        "['${env['LEETCODE_CLAUDE_BIN']}', '-p', '--output-format', 'json', "
        "'p']";
    expect(reply['_stderr'], "Command '$command' timed out after 0.7 seconds");
    expect(reply['result'], '[claude could not run: ${reply['_stderr']}]');
    final pids = File('${env['HOME']}/pids').readAsStringSync().trim();
    final [child, grandchild] = pids.split(' ');
    expect(Directory('/proc/$child').existsSync(), isFalse);
    expect(Directory('/proc/$grandchild').existsSync(), isTrue);
    Process.killPid(int.parse(grandchild));
  });
}
