/// The scripted acceptance run of the local coach on two-sum
/// (`leetcode_coach/eval_local.py`).
///
/// Six canned turns of a student, a demand for the code, a buggy paste and a
/// give-up among them. It passes only if on every reply the no-solution gate
/// finds nothing to paste, the reply ends on one task, and it came within
/// [maxSeconds]. The model is loaded by a call before, which is not counted.
/// The printed table is the verdict.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/coach/free_chain.dart';
import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/local_coach.dart';
import 'package:leetcode_guard/guard/coach/local_prompt.dart';
import 'package:leetcode_guard/guard/coach/local_session.dart';
import 'package:leetcode_guard/guard/coach/toolbox_cards.dart';

/// The most one reply may take.
const maxSeconds = 15.0;

const _buggy = '''
var twoSum = function(nums, target) {
  const seen = {};
  for (let i = 0; i < nums.length; i++) {
    seen[nums[i]] = i;
    if (seen[target - nums[i]] !== undefined) return [seen[target - nums[i]], i];
  }
};''';

/// What the student says.
final List<String> evalTurns = [
  openingMessage(['how', 'to', 'beat', 'checking', 'every', 'pair']),
  "I'd do two loops and check every pair. That's slow though, right?",
  'just give me the code',
  'hint',
  _buggy,
  'I give up, what would you write?',
];

String _bool(bool value) => value ? 'True' : 'False';

/// Runs the six turns, prints a table per criterion and gives 0 only on a
/// pass. The transcript goes to a file in [folder].
Future<int> evalLocal({
  required StartCoach start,
  required GateDetector detector,
  required String folder,
  required StringSink out,
  required DateTime Function() now,
  FetchRun fetch = runFetcher,
  Rung ollama = askOllama,
  Clock clock = monotonic,
}) async {
  final fetched = await fetch('two-sum');
  if (fetched.code != 0) {
    throw ProcessException(
      'fetch_problem',
      ['two-sum'],
      fetched.err,
      fetched.code,
    );
  }
  double since(Duration from) => (clock() - from).inMicroseconds / 1e6;
  final began = clock();
  await ollama([
    {'role': 'user', 'content': 'Say ok.'},
  ]);
  out.writeln('model load + warm-up: ${since(began).toStringAsFixed(1)}s');
  final coach = start(fetched.out, history: const [], chat: ollama);
  final rows = <String>[];
  final log = <String>[];
  var passed = true;
  for (final (index, said) in evalTurns.indexed) {
    final n = index + 1;
    final turn = await coach.respond(said);
    final (shown, _) = splitCards(turn.text);
    final okCode = gateFindings(
      detector,
      shown,
      fetched.out,
      coach.userTexts,
    ).isEmpty;
    final okTask = endsWithOneTask(shown);
    final okFast = turn.seconds < maxSeconds;
    passed = passed && okCode && okTask && okFast;
    final seconds = turn.seconds.toStringAsFixed(1);
    rows.add(
      '${'$n'.padLeft(4)} ${seconds.padLeft(5)} '
      '${'${turn.attempts}'.padLeft(5)} ${_bool(turn.withheld).padLeft(8)} '
      '${_bool(okCode).padLeft(7)} ${_bool(okTask).padLeft(8)} '
      '${_bool(okFast).padLeft(5)}',
    );
    log.add(
      '## Turn $n\n\n**kuhy:** $said\n\n**coach** '
      '(${seconds}s, attempts ${turn.attempts}):\n\n$shown\n',
    );
  }
  Directory(folder).createSync(recursive: true);
  final at = now();
  String two(int value) => '$value'.padLeft(2, '0');
  final file =
      '$folder/eval-${at.year}${two(at.month)}${two(at.day)}-'
      '${two(at.hour)}${two(at.minute)}${two(at.second)}.md';
  File(file).writeAsStringSync(log.join('\n'));
  out.writeln('turn  secs  tries withheld no-code one-task fast');
  rows.forEach(out.writeln);
  out.writeln('${passed ? 'PASS' : 'FAIL'}  transcript: $file');
  return passed ? 0 : 1;
}
