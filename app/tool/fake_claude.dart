/// Dev only: a scripted stand-in for `claude -p`, reached through
/// `LEETCODE_CLAUDE_BIN` (`tool/coach_live_check.sh`).
///
/// Reads `$FAKE_CLAUDE_DIR/script.json`: `{"haiku": [...], "coach": [...]}`.
/// A call made with `--model haiku` is the checker; any other is the coach.
/// Each call takes the next answer of its kind: `{"result": "..."}` is
/// printed the way `--output-format json` prints it, `{"exit": n,
/// "stderr": "..."}` fails, `"sleep": s` delays either (a slow turn). Each
/// call adds `{"kind", "args", "prompt", "log"}` to `calls.jsonl`, which
/// proves what reached the model.
library;

import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final root = Platform.environment['FAKE_CLAUDE_DIR']!;
  final model = args.indexOf('--model');
  final kind = model >= 0 && args[model + 1] == 'haiku' ? 'haiku' : 'coach';
  final call = {
    'kind': kind,
    'args': args.sublist(0, args.length - 1),
    'prompt': args.last,
    'log': Platform.environment['LEETCODE_COACH_LOG'] ?? '',
  };
  File('$root/calls.jsonl').writeAsStringSync(
    '${jsonEncode(call)}\n',
    mode: FileMode.append,
    flush: true,
  );
  final counter = File('$root/$kind.used');
  final used = counter.existsSync() ? int.parse(counter.readAsStringSync()) : 0;
  counter.writeAsStringSync('${used + 1}');
  final script = jsonDecode(
    File('$root/script.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final answer = (script[kind]! as List)[used] as Map<String, Object?>;
  final wait = answer['sleep'] as num? ?? 0;
  await Future<void>.delayed(Duration(milliseconds: (wait * 1000).round()));
  if (answer['exit'] case final int code) {
    stderr.write(answer['stderr'] ?? '');
    await stderr.flush();
    exit(code);
  }
  stdout.write(jsonEncode({'result': answer['result'], 'session_id': 'fake'}));
  await stdout.flush();
}
