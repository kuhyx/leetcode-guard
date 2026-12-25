/// The coaching REPL of /leetcode, which only ever shows the reply that the
/// gate let through (`leetcode_coach/leetcode_repl.py`).
///
/// In the interactive TUI a Stop hook runs after the reply has streamed, so a
/// refused reply is already on screen before its rewrite. `claude -p` returns
/// nothing until the hooks are done, so this loop is the one client where the
/// gate really keeps text from the user. Each turn is one `claude -p --resume`.
///
/// Every block first passes the phase gate: code sent before an accepted
/// `req:` list is refused here and never reaches the model. When Claude
/// answers with its usage limit, the session goes on on the free models.
///
/// A block ends at an empty line. `quit` or Ctrl-D leaves; Ctrl-C is left to
/// the system, which ends the program.
library;

import 'package:leetcode_guard/guard/coach/claude_cli.dart';
import 'package:leetcode_guard/guard/coach/local_session.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// The first word that asks for the report (`report.COMMAND`).
const reportCommand = 'report';

/// The first words of a cluster session (`cluster_cli.COMMANDS`).
const clusterCommands = {'due', '--cluster', '--retest'};

/// The variable that chooses Claude's model.
const modelVariable = 'LEETCODE_MODEL';

const _usage = [
  'Usage: leetcode [--local] <url-or-slug> [what you are stuck on...]',
  '  LEETCODE_MODEL=sonnet|fable leetcode ...   (default: opus)',
  '  --local   coach on the local Ollama model (free, offline)',
  '  leetcode due | --cluster <name> | --retest <slug>   (--dry-run)',
  '  leetcode report   req-before-code, max rung, reveal per problem',
];

/// One `claude -p` turn with [environment] laid over this program's.
typedef AskClaude = Future<Json> Function(
  List<String> arguments,
  String prompt,
  Map<String, String> environment,
);

/// Coaches on one problem: `<url-or-slug> [stuck on...]`.
typedef StartSession = Future<int> Function(List<String> problem);

/// Lines of [line] up to an empty one; null when the input ended with nothing
/// typed. [line] gives null at the end of the input.
String? readBlock(String? Function() line, StringSink out) {
  out.write('\nyou> ');
  final lines = <String>[];
  while (true) {
    final next = line();
    if (next == null) {
      guardLog('stdin closed (Ctrl-D); ending the block');
      return lines.isEmpty ? null : lines.join('\n');
    }
    if (isBlank(next)) {
      if (lines.isNotEmpty) return lines.join('\n');
      continue;
    }
    lines.add(next);
  }
}

/// The `leetcode` command.
class Repl {
  /// A REPL on [local]'s console.
  const new({
    required this.local,
    required this.openGate,
    required this.report,
    required this.cluster,
    required this.ask,
    this.environment = const {},
  });

  /// The console and the coaching without Claude.
  final LocalSession local;

  /// The phase gate of a problem (`PhaseGate.open`).
  final PhaseGate Function(String problem) openGate;

  /// `report.main`.
  final Future<int> Function(List<String> argv) report;

  /// `cluster_cli.main`: [StartSession] starts the problem it chose.
  final Future<int> Function(List<String> argv, StartSession start) cluster;

  /// The variables of this program.
  final Map<String, String> environment;

  /// Claude: `askClaude` with its third argument as `env`.
  final AskClaude ask;

  /// The Claude session; hands over to the free models at a usage limit.
  Future<int> runClaude(String model, List<String> problem) async {
    final out = local.out;
    final gate = openGate(problem.first);
    final opener = openingMessage(problem.sublist(1));
    final first = await ask(
      ['--model', model],
      '/leetcode ${problem.join(' ')}',
      gate.environment,
    );
    if (isLimitHit(first)) {
      final why = _field(first, 'result', 'usage limit');
      out.writeln('[$why -- switching to the free models]');
      return await local.run(problem.first, [], opener, gate: gate, free: true);
    }
    final session = first['session_id'];
    out.writeln(gate.afterReply(_field(first, 'result', '')));
    if (session == null || session == '' || session == false) return 1;
    final history = [
      {'role': 'user', 'content': opener},
      {'role': 'assistant', 'content': _field(first, 'result', '')},
    ];
    while (true) {
      final block = local.read();
      if (block == null || isQuit(block)) return 0;
      final sent = await local.screen(gate, block);
      if (sent == null) continue;
      out.writeln('\n...');
      final reply = await ask(
        ['--model', model, '--resume', pythonStr(session)],
        sent,
        gate.environment,
      );
      if (isLimitHit(reply)) {
        final why = _field(reply, 'result', 'usage limit');
        out.writeln('[$why -- continuing on the free models]');
        return await local.run(
          problem.first,
          history,
          sent,
          gate: gate,
          free: true,
        );
      }
      out.writeln(gate.afterReply(_field(reply, 'result', '')));
      history.addAll([
        {'role': 'user', 'content': sent},
        {'role': 'assistant', 'content': _field(reply, 'result', '')},
      ]);
    }
  }

  String _field(Json reply, String key, String missing) =>
      reply.containsKey(key) ? pythonStr(reply[key]) : missing;

  /// One coaching session for `<url-or-slug> [stuck on...]`.
  Future<int> startSession(
    List<String> problem, {
    required bool offline,
  }) async {
    if (!offline) {
      return await runClaude(environment[modelVariable] ?? 'opus', problem);
    }
    final opener = openingMessage(problem.sublist(1));
    final gate = openGate(problem.first);
    return await local.run(problem.first, [], opener, gate: gate);
  }

  /// Parses `[--local] <url-or-slug> [stuck on...]` (or `report`) and runs it.
  Future<int> run(List<String> argv) async {
    final offline = argv.contains('--local');
    final args = argv.where((a) => a != '--local').toList();
    if (args case [reportCommand, ...final rest]) return await report(rest);
    if (args.isEmpty || args.first == '-h' || args.first == '--help') {
      _usage.forEach(local.out.writeln);
      return 0;
    }
    Future<int> start(List<String> problem) =>
        startSession(problem, offline: offline);
    if (clusterCommands.contains(args.first)) return await cluster(args, start);
    return await start(args);
  }
}
