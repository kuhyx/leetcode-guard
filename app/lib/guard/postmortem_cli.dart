/// `--postmortem-dry-run UNIT`: the tutor's post-mortem of a unit, writing no
/// ledger row and no tutor file (`_postmortem_cli.py`).
///
/// The tutor's model call outlives the action cap, so it answers 75 (pending)
/// until the report is ready: call again. Its output is relayed as it is and
/// its exit code is this command's.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/unit_finish.dart';

/// The exit code when there is no request to hand to the tutor.
const exitRefused = 2;

/// How long the tutor has to answer.
const tutorTimeout = Duration(seconds: 50);

/// How the tutor is run; the default is [runTutor].
typedef TutorRunner = Future<({int code, String output})> Function(
  List<String> argv,
  String cwd,
);

/// The tutor call for [unit] and where to run it. `LCG_TUTOR_PYTHON` and
/// `LCG_TUTOR_DIR` override what `tutor.service` runs.
({List<String> argv, String cwd}) tutorCommand(
  String unit, [
  Map<String, String>? environment,
]) {
  final env = environment ?? Platform.environment;
  final home = env['HOME']!;
  String or(String name, String fallback) {
    final set = env[name];
    return set == null || set.isEmpty ? '$home/$fallback' : set;
  }

  final python = or('LCG_TUTOR_PYTHON', 'src/tutor/.venv/bin/python');
  return (
    argv: [python, '-m', 'tutor', 'postmortem', unit, '--dry-run'],
    cwd: or('LCG_TUTOR_DIR', '.local/lib/tutor-live/current'),
  );
}

String _lines(List<int> bytes) => utf8
    .decode(bytes, allowMalformed: true)
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n');

/// Runs the tutor: its exit code, and its output with the end of its errors.
Future<({int code, String output})> runTutor(
  List<String> argv,
  String cwd, {
  Duration timeout = tutorTimeout,
}) async {
  ({int code, String output}) failed(Object why) {
    guardLog('tutor dry run did not answer: $why');
    return (code: 1, output: 'failed: the tutor did not answer: $why');
  }

  final Process process;
  try {
    process = await Process.start(
      argv.first,
      argv.sublist(1),
      workingDirectory: cwd,
    );
  } on ProcessException catch (error) {
    return failed(error.message);
  }
  final out = <int>[];
  final err = <int>[];
  final reading = [
    process.stdout.listen(out.addAll),
    process.stderr.listen(err.addAll),
  ];
  final closed = Future.wait([for (final one in reading) one.asFuture<void>()]);
  final int code;
  try {
    // A child of the tutor may hold the pipes after it: they count too.
    code = await Future(() async {
      await closed;
      return await process.exitCode;
    }).timeout(timeout);
  } on TimeoutException catch (error) {
    process.kill(ProcessSignal.sigkill);
    for (final one in reading) {
      unawaited(one.cancel());
    }
    return failed(error);
  }
  final errors = _lines(err).runes.toList();
  final tail = errors.length > 2000
      ? errors.sublist(errors.length - 2000)
      : errors;
  return (
    code: code,
    output: (_lines(out) + String.fromCharCodes(tail)).trimRight(),
  );
}

/// Signs the request for [unit], asks the tutor, says its answer through [say]
/// and gives its exit code.
Future<int> cmdPostmortemDryRun(
  String unit, {
  required GuardFiles files,
  required Curriculum? curriculum,
  required DateTime now,
  required void Function(String line) say,
  String keyPath = defaultKeyPath,
  TutorRunner runner = runTutor,
  Map<String, String>? environment,
}) async {
  final key = HmacKey.read(keyPath);
  final ledger = Ledger.load(files.ledger, key);
  final row = curriculum == null
      ? null
      : UnitFinish(
          ledger: ledger,
          curriculum: curriculum,
          pool: ProblemPool.load(files.pool, key),
          files: files,
          key: key,
          now: now,
        ).preview(unit);
  if (curriculum == null) guardLog('$unit is not a unit with tutor theory');
  if (row == null) {
    say('refused: $unit has no tutor theory or the pool is not signed');
    return exitRefused;
  }
  final command = tutorCommand(unit, environment);
  final answer = await runner(command.argv, command.cwd);
  say(answer.output);
  return answer.code;
}
