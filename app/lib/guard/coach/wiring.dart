/// What joins the coach's modules into one program: the adapters between the
/// seams of one module and the functions of another
/// (`leetcode_coach/relay/coach.py`, `leetcode_coach/toolbox_cards.py`).
library;

import 'dart:io';

import 'package:leetcode_guard/guard/coach/answer_key.dart';
import 'package:leetcode_guard/guard/coach/card_rules.dart';
import 'package:leetcode_guard/guard/coach/claude_cli.dart';
import 'package:leetcode_guard/guard/coach/free_chain.dart';
import 'package:leetcode_guard/guard/coach/gate_detector.dart';
import 'package:leetcode_guard/guard/coach/local_coach.dart';
import 'package:leetcode_guard/guard/coach/make_cards.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/relay_cards.dart';
import 'package:leetcode_guard/guard/coach/relay_chat.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_runcode.dart' as node;
import 'package:leetcode_guard/guard/coach/relay_turns.dart' as turns;
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/coach/wiring_cards.dart';
import 'package:leetcode_guard/guard/coach/wiring_gate.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/shipped.dart';

export 'package:leetcode_guard/guard/coach/wiring_cards.dart';
export 'package:leetcode_guard/guard/coach/wiring_gate.dart';

/// The skill folder of /leetcode under [home], its link resolved; the link's
/// own path while it leads nowhere.
String skillFolder(String home) {
  final link = '$home/.claude/skills/leetcode';
  try {
    return Directory(link).resolveSymbolicLinksSync();
  } on FileSystemException {
    return link;
  }
}

/// The toolbox every reader takes, asked again at each use: the one that
/// `toolbox add` writes, so that a new entry is there at once, and [shipped]'s
/// while the skill folder has none.
String toolboxFile(String home, Shipped shipped) {
  final own = '${skillFolder(home)}/toolbox.json';
  return File(own).existsSync() ? own : shipped.toolbox;
}

/// The toolbox file for the `toolbox` command: `add` never writes the built
/// copy.
String toolboxFileFor(List<String> args, String home, Shipped shipped) =>
    args.where((arg) => !arg.startsWith('-')).firstOrNull == 'add'
    ? '${skillFolder(home)}/toolbox.json'
    : toolboxFile(home, shipped);

/// `gate_detector`, as the local coach asks for it.
const GateDetector gateDetector = (
  starterIdentifiers: starterIdentifiers,
  allowedText: allowedText,
  offendingSnippets: offendingSnippets,
);

/// `card_rules`, as the card builder asks for it.
const CardRules cardRules = (
  validate: cardErrors,
  table: cardTable,
  escaped: escapedCards,
);

/// Haiku's `claude -p` with the free chain behind it.
Models realModels({
  Map<String, String>? environment,
  ChildRunner run = runChild,
  List<Rung>? rungs,
}) => Models(
  claude: (args, prompt, {required timeout}) => askClaude(
    args,
    prompt,
    timeout: timeout,
    inherited: environment,
    run: run,
  ),
  limitHit: isLimitHit,
  free: (messages, {required timeout}) async {
    final reply = rungs == null
        ? await askFree(messages, timeout: timeout)
        : await askFree(messages, timeout: timeout, rungs: rungs);
    return (text: reply.text, via: reply.via);
  },
);

/// The environment of a child of a session that was started for [cluster];
/// without one the variable is absent, whatever [outer] holds.
Map<String, String> sessionEnvironment(
  Map<String, String> outer,
  String? cluster,
) => {
  for (final MapEntry(:key, :value) in outer.entries)
    if (key != clusterVariable) key: value,
  clusterVariable: ?cluster,
};

/// `local_coach.LocalCoach` as the relay's chat starts it.
LocalStart localStart(String folder) =>
    ({
      required statement,
      required history,
      required chat,
      required leakGuard,
    }) => _LocalTurns(
      LocalCoach.start(
        statement,
        skillFolder: folder,
        gate: gateDetector,
        history: history,
        chat: chat,
        leakGuard: leakGuard,
      ),
    );

class _LocalTurns implements LocalTurns {
  const new(this.coach);
  final LocalCoach coach;
  @override
  Future<String> respond(String text) async => (await coach.respond(text)).text;
}

/// The name of the cluster in the file at [clusters] that holds [slug]
/// (`progress.cluster_of`).
String? clusterOf(String clusters, String slug) {
  final file = loadToolboxJson(clusters)['clusters']! as Json;
  for (final MapEntry(key: name, value: problems) in file.entries) {
    if ((problems! as List<Object?>).any((p) => (p! as Json)['slug'] == slug)) {
      return name;
    }
  }
  return null;
}

/// The relay's seams over the real modules.
class CoachSeams implements HostDeps {
  /// The host of one relay.
  const new({
    required this.models,
    required this.logs,
    required this.toolbox,
    required this.answerKey,
    required this.clusters,
    required this.cardTools,
    required this.cardsDryRun,
    this.fetcher = turns.fetchStatement,
  });

  @override
  final Models models;

  /// The session files.
  final SessionLogs logs;

  /// `toolboxFile`.
  final String Function() toolbox;

  /// The answer key's file.
  final String answerKey;

  /// The clusters' file.
  final String clusters;

  @override
  final CardTools cardTools;

  @override
  final bool cardsDryRun;

  /// LeetCode's statement.
  final Future<(String, String)?> Function(String slug) fetcher;

  @override
  Toolbox box() => loadToolboxSafe(toolbox());

  @override
  Map<String, Answer> answers() => loadAnswers(answerKey);

  @override
  Future<(String, String)?> fetch(String slug) => fetcher(slug);

  @override
  Future<Json> runCode(String code, String statement) =>
      node.runCode(code, statement);

  @override
  GateRules get gateRules => CoachRules(models);

  @override
  GateLog logAt(String path) => CoachLog(logs, path);

  @override
  String logPath(String slug, DateTime day) =>
      logs.path(slug, day: Day.local(day));

  @override
  String? clusterOf(String slug) => _clusterOf(clusters, slug);
}

const String? Function(String, String) _clusterOf = clusterOf;
