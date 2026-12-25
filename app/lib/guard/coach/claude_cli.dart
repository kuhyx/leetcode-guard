/// The one `claude -p` call that the coach and the graders share
/// (`leetcode_coach/claude_cli.py`).
///
/// A binary that cannot start or hangs comes back as an error reply, never as
/// an exception: the callers take it as "Claude did not answer" and go on.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// What a child process left behind.
typedef Finished = ({int code, String out, String err});

/// Runs a program to its end; throws [ProcessException] when it cannot start
/// and [TimeoutException] when it was killed at the timeout.
typedef ChildRunner = Future<Finished> Function(
  String program,
  List<String> arguments, {
  Map<String, String>? environment,
  String? cwd,
  Duration? timeout,
});

/// The HTTP status of a spent plan.
const rateLimitStatus = 429;

/// How Claude says that the plan is spent: the synthetic reply "You've hit
/// your session limit", or a banner of Claude Code ("5-hour limit reached").
final _limit = RegExp(
  'hit your (?:$pythonWord+ )?limit'
  r'|(?:usage|session|weekly|daily|opus|sonnet|\p{Nd}+-hour) limit reached',
  caseSensitive: false,
  unicode: true,
);

final _lineEnd = RegExp('\r\n?');

/// `LEETCODE_CLAUDE_BIN`, else `claude` from `PATH`; looked up per call, so a
/// test can point a running program at a fake.
String claudeBin(Map<String, String> environment, {Which? which}) {
  final set = environment['LEETCODE_CLAUDE_BIN'] ?? '';
  if (set.isNotEmpty) return set;
  final find = which ?? (name) => findProgram(name, environment);
  return find('claude') ?? 'claude';
}

/// Runs one program with no input. At [timeout] the program itself is killed
/// (not its children) and what it wrote is dropped.
Future<Finished> runChild(
  String program,
  List<String> arguments, {
  Map<String, String>? environment,
  String? cwd,
  Duration? timeout,
}) async {
  final process = await Process.start(
    program,
    arguments,
    workingDirectory: cwd,
    environment: environment,
    includeParentEnvironment: environment == null,
  );
  // At its end from the start: `claude -p` would wait for more.
  unawaited(process.stdin.close());
  final out = BytesBuilder(copy: false);
  final err = BytesBuilder(copy: false);
  final reading = [
    process.stdout.listen(out.add),
    process.stderr.listen(err.add),
  ];
  // A grandchild that holds the pipes counts too, as in Python.
  final ended = Future.wait([for (final one in reading) one.asFuture<void>()])
      .then((_) => process.exitCode);
  try {
    final code = await (timeout == null ? ended : ended.timeout(timeout));
    return (code: code, out: _text(out), err: _text(err));
  } on TimeoutException {
    process.kill(ProcessSignal.sigkill);
    for (final one in reading) {
      unawaited(one.cancel());
    }
    await process.exitCode;
    rethrow;
  }
}

String _text(BytesBuilder bytes) => utf8
    .decode(bytes.takeBytes(), allowMalformed: true)
    .replaceAll(_lineEnd, '\n');

/// One `claude -p` turn: its JSON answer with `_stderr`, or a stand-in.
///
/// [env] is laid over the environment of the child only: the relay gives each
/// session its own `LEETCODE_COACH_LOG` this way. [inherited] is the
/// environment below it, this program's own unless a test says otherwise.
Future<Json> askClaude(
  List<String> args,
  String prompt, {
  Duration? timeout,
  Map<String, String> env = const {},
  Map<String, String>? inherited,
  ChildRunner run = runChild,
}) async {
  final outer = inherited ?? Platform.environment;
  final program = claudeBin(outer);
  final arguments = ['-p', ...args, '--output-format', 'json', prompt];
  final Finished done;
  try {
    done = await run(
      program,
      arguments,
      environment: {...outer, 'CLAUDE_TTY_FIX_OFF': '1', ...env},
      cwd: outer['HOME'],
      timeout: timeout,
    );
  } on ProcessException catch (error) {
    return _notRun(
      '[Errno ${error.errorCode}] ${error.message}: ${pythonRepr(program)}',
    );
  } on TimeoutException {
    final command = [program, ...arguments].map(pythonRepr).join(', ');
    final seconds = pythonFloat(timeout!.inMicroseconds / 1e6);
    return _notRun("Command '[$command]' timed out after $seconds seconds");
  }
  final said = pythonStrip(done.err);
  final reply = {..._read(done.out), '_stderr': said};
  if (done.code != 0 && !reply.containsKey('result')) {
    reply['result'] = '[claude exited ${done.code}]\n$said';
  }
  return reply;
}

Json _notRun(String why) {
  guardLog('claude -p could not run: $why');
  return {'result': '[claude could not run: $why]', '_stderr': why};
}

Json _read(String out) {
  if (isBlank(out)) return {};
  try {
    if (decodeLine(_escapeControls(out)) case final Json reply) return reply;
  } on FormatException catch (error) {
    guardLog('claude -p printed something that is not JSON: ${error.message}');
  }
  return {};
}

/// [json] with the control characters inside its strings escaped: Claude may
/// print them raw (`strict=False` of Python's `json.loads`).
String _escapeControls(String json) {
  final out = StringBuffer();
  var inside = false;
  var escaped = false;
  for (final unit in json.codeUnits) {
    if (inside && !escaped && unit < 0x20) {
      out.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
      continue;
    }
    if (unit == 0x22 && !escaped) inside = !inside;
    escaped = unit == 0x5c && !escaped;
    out.writeCharCode(unit);
  }
  return out.toString();
}

/// Whether Claude refused this turn because the plan's usage limit is spent.
bool isLimitHit(Json reply) =>
    reply['api_error_status'] == rateLimitStatus ||
    _limit.hasMatch(
      foldedI('${reply['result'] ?? ''}\n${reply['_stderr'] ?? ''}'),
    );
