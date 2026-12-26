/// `leetcode_coach`: the /leetcode coach, one program for what Python had as
/// modules (`repl`, `relay`, `stop_gate`, `fetch_problem`, `history`,
/// `make_cards`, `toolbox_cards`, `review_cli`, `eval_local`), and `call`,
/// through which tutor uses the coach's rules.
///
/// Only wiring: the rules live in `lib/guard/coach`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/anki_connect.dart';
import 'package:leetcode_guard/guard/coach/claude_cli.dart';
import 'package:leetcode_guard/guard/coach/cluster_cli.dart';
import 'package:leetcode_guard/guard/coach/eval_local.dart';
import 'package:leetcode_guard/guard/coach/fetch_problem.dart';
import 'package:leetcode_guard/guard/coach/flagged.dart';
import 'package:leetcode_guard/guard/coach/guard_bridge.dart';
import 'package:leetcode_guard/guard/coach/history.dart';
import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/local_coach.dart';
import 'package:leetcode_guard/guard/coach/local_session.dart';
import 'package:leetcode_guard/guard/coach/make_cards.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/program_calls.dart';
import 'package:leetcode_guard/guard/coach/relay_app.dart';
import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/repl.dart';
import 'package:leetcode_guard/guard/coach/review_cli.dart';
import 'package:leetcode_guard/guard/coach/review_ledger.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/stop_gate.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart' show loadToolboxSafe;
import 'package:leetcode_guard/guard/coach/toolbox_cards.dart';
import 'package:leetcode_guard/guard/coach/toolbox_cards_cli.dart';
import 'package:leetcode_guard/guard/coach/wiring.dart';
import 'package:leetcode_guard/guard/error_report.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;
import 'package:leetcode_guard/guard/program_end.dart';
import 'package:leetcode_guard/guard/shipped.dart';

const _usage =
    'usage: leetcode-coach '
    '{repl,relay,stop-gate,fetch,history,cards,toolbox,review,eval,call} ...';

/// The subcommands whose warnings reach stderr.
const _loud = {'relay', 'stop-gate', 'toolbox', 'review', 'call'};

void main(List<String> argv) {
  final errors = installErrors();
  // Python's coach keeps its warnings to itself (a NullHandler), but for the
  // relay, which sets up a log, and the modules that warn under `-m`. A crash
  // is printed everywhere.
  final say = guardLog;
  if (!_loud.contains(argv.firstOrNull)) guardLog = (_) {};
  void crash(Object error, StackTrace stack) {
    if (readerGone(error)) return;
    guardLog = say;
    errors.uncaught(error, stack);
  }

  final run = runZonedGuarded(() async {
    var code = 1;
    try {
      code = await _run(argv);
    } on Object catch (error, stack) {
      crash(error, stack);
    }
    await endProgram(code, failed: crash);
  }, crash);
  unawaited(run);
}

final Map<String, String> _env = Platform.environment;
final String _home = _env['HOME'] ?? '';
final GuardFiles _files = GuardFiles.real();
final Shipped _shipped = Shipped.around(Platform.resolvedExecutable);

String _toolbox() => toolboxFile(_home, _shipped);

SessionLogs _logs([Map<String, String> more = const {}]) =>
    SessionLogs.read(_files, {..._env, ...more}, DateTime.now);

CardDelivery _delivery() => CardDelivery(
  folder: cardsFolder(_home),
  anki: AnkiConnect(ankiSender()),
  rules: cardRules,
);

Future<int> _run(List<String> argv) async {
  if (argv case [final command, ...final rest]) {
    switch (command) {
      case 'repl':
        return await _repl(rest);
      case 'relay':
        return await _relay();
      case 'stop-gate':
        return StopGate.of(
          _env,
          packageFolder: skillFolder(_home),
          toolboxPath: _toolbox(),
        ).run(
          await stdin.fold(<int>[], (all, part) => all..addAll(part)),
          out: stdout,
        );
      case 'fetch':
        return await fetchProblemMain(rest, out: stdout, err: stderr);
      case 'history':
        return historyMain(rest, files: _files, out: stdout, err: stderr);
      case 'cards':
        return await makeCardsCommand(
          rest,
          delivery: _delivery(),
          appendCurrent: _logs().appendRunning,
        );
      case 'toolbox':
        return toolboxCardsMain(
          rest,
          path: toolboxFileFor(rest, _home, _shipped),
          load: loadToolboxJson,
          out: stdout.writeln,
          err: stderr.writeln,
        );
      case 'review':
        return ReviewCli(
          report: guardReport(_files),
          ledger: ReviewLedger.of(_files),
          logs: _logs(),
          skeletons: _shipped.skeletons,
          out: stdout,
          err: stderr,
          sheetOut: stdout.add,
        ).main(rest);
      case 'eval':
        return await _eval();
      case 'call':
        return await _call(rest);
    }
  }
  stderr.writeln(_usage);
  return 2;
}

Future<int> _call(List<String> rest) => programCall(
  rest,
  ProgramCalls(
    shipped: _shipped,
    toolbox: _toolbox,
    logs: _logs(),
    delivery: _delivery(),
    models: realModels(),
    dryRun: cardsDryRun(),
  ),
  read: () async {
    // The other program answers only what has reached it.
    await drained(stdout, failed: Error.throwWithStackTrace);
    return _line();
  },
  out: stdout,
  err: stderr,
);

Future<int> _relay() {
  final models = realModels();
  return runRelay(
    host: CoachSeams(
      models: models,
      logs: _logs(),
      toolbox: _toolbox,
      answerKey: _shipped.answerKey,
      clusters: _shipped.clusters,
      cardTools: CoachCards(_toolbox, _delivery()),
      cardsDryRun: cardsDryRun(),
    ),
    startLocal: localStart(_shipped.coachFolder),
    probe: () => recentAccepted(_files),
    files: _files,
  );
}

String? _line() => stdin.readLineSync(encoding: utf8);

LocalCoach _start(
  String statement, {
  required List<ChatMessage> history,
  required CoachChat chat,
  LeakGuard? leakGuard,
}) => LocalCoach.start(
  statement,
  skillFolder: _shipped.coachFolder,
  gate: gateDetector,
  history: history,
  chat: chat,
  leakGuard: leakGuard,
);

Future<int> _eval() => evalLocal(
  start: _start,
  detector: gateDetector,
  folder: '${File(_files.coachSessions).parent.path}/eval',
  out: stdout,
  now: DateTime.now,
);

Future<int> _repl(List<String> argv) {
  // What a cluster command chose for the session it starts.
  var outer = _env;
  SessionLogs logs() => SessionLogs.read(_files, outer, DateTime.now);
  final local = LocalSession(
    read: () => readBlock(_line, stdout),
    out: stdout,
    start: _start,
    deliver: (payload, environment) => deliverCards(
      payload,
      build: cardBuilder(
        delivery: _delivery(),
        logs: _logs,
        environment: environment,
      ),
      toolboxPath: _toolbox(),
      load: loadToolboxJson,
    ),
    confirm: () => confirmGpu(
      ask: (question) {
        stdout.write(question);
        return _line();
      },
      out: stdout,
    ),
  );
  PhaseGate openGate(String problem) {
    final log = logs().path(problem);
    return PhaseGate.open(
      problem,
      log: CoachLog(logs(), log),
      toolbox: loadToolboxSafe(_toolbox()),
      // Python exports the log for the whole process, so the `claude` that
      // checks a list or a message inherits it too.
      rules: CoachRules(
        realModels(environment: {...outer, sessionLogVariable: log}),
      ),
      fetch: fetchedStatement,
      slug: problemSlug,
    );
  }

  return Repl(
    local: local,
    environment: _env,
    openGate: openGate,
    report: (rest) async =>
        reportMain(rest, logs: logs(), out: stdout, err: stderr),
    cluster: (rest, start) => clusterMain(
      rest,
      start: (words, cluster) {
        outer = sessionEnvironment(_env, cluster);
        return start(words);
      },
      accepted: acceptedOnLeetCode(_files),
      logs: logs(),
      clusters: _shipped.clusters,
      out: stdout,
      err: stderr,
    ),
    ask: (arguments, prompt, environment) =>
        askClaude(arguments, prompt, env: environment, inherited: outer),
  ).run(argv);
}
