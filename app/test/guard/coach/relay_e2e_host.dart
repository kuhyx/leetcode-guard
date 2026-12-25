// The host of the end-to-end test: the real gate, session log, card builder
// and node; only the models and the statement are fakes.
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/answer_key.dart';
import 'package:leetcode_guard/guard/coach/card_rules.dart';
import 'package:leetcode_guard/guard/coach/local_prompt.dart' as local;
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/relay_cards.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_runcode.dart' as node;
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/shape.dart' as shape;
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/coach/toolbox_cards.dart' as cards;
import 'package:leetcode_guard/guard/files.dart';

import '../home.dart';

/// What the answer key says the constraint forces; it must never leak.
const designRule = 'Equal values must cancel each other out in constant space';

const _statement = '''
# 268. Missing Number (Easy)
Tags: Array, Math, Bit Manipulation

Given an array `nums` containing `n` distinct numbers in the range `[0, n]`.

**Example 1:**

**Input:** nums = [3,0,1]

**Output:** 2

**Example 2:**

**Input:** nums = [0,1]

**Output:** 2

**Example 3:**

**Input:** nums = [9,6,4,2,3,5,7,0,1]

**Output:** 8

## Starter code (javascript)
```
var missingNumber = function(nums) {

};
```
''';

const Map<String, Object> _toolbox = {
  'properties': {
    'self-inverse': 'applying it twice undoes it',
    'commutative': 'order does not matter',
    'lookup-by-key': 'finds a value by its key',
    'closed-form-total': 'the total is known in advance',
  },
  'entries': [
    {
      'name': 'XOR',
      'aliases': <String>[],
      'properties': ['self-inverse', 'commutative'],
    },
    {
      'name': 'hash map',
      'aliases': <String>[],
      'properties': ['lookup-by-key'],
    },
    {
      'name': 'sum formula',
      'aliases': <String>[],
      'properties': ['closed-form-total'],
    },
  ],
};

const Map<String, Object> _answers = {
  'problems': {
    'missing-number': {
      'design_rule': designRule,
      'entries': ['XOR'],
      'also_accepted': ['sum formula'],
      'key_requirements': ['self-inverse'],
      'postmortem_points': ['pairs cancel'],
    },
  },
};

/// The coach session's log, over the real `session_log`.
class _Log implements GateLog {
  new(this._logs, this.path);
  final SessionLogs _logs;
  @override
  final String path;
  @override
  void append(String event, [Json fields = const {}]) =>
      _logs.append(path, event, fields);
  @override
  List<Json> events() => currentSession(readSession(path));
  @override
  bool hasCode() => _logs.running == path;
}

/// The gate's questions, answered by the real modules.
class _Rules implements GateRules {
  new(this.models);
  final Models models;

  ReqCheck _record(Check c) =>
      (verdict: c.verdict, missing: c.missing, via: c.via);

  @override
  bool isSql(String statement) => shape.isSql(statement);
  @override
  ReqCheck shapeCheck(String block) => _record(shape.checkShape(block));
  @override
  Future<ReqCheck> reqCheck(
    String statement,
    String block,
    Toolbox box,
  ) async => _record(await checkReq(models, statement, block, box));
  @override
  Future<bool> looksLikeCode(String block) =>
      // Only asked when the patterns cannot tell.
      Future.syncValue(false);
  @override
  String reqNote(
    ReqCheck result,
    int tries, {
    required bool forced,
    required int limit,
    required Toolbox box,
  }) => shape.reqNote(
    Check(result.verdict, missing: result.missing, via: result.via),
    tries,
    forced: forced,
    limit: limit,
    box: box,
  );
  @override
  String refusal(int tries, int limit, {required bool sql}) =>
      shape.refusal(tries, limit, sql: sql);
  @override
  (String, String?) splitRung(String text) => local.splitRung(text);
}

class _Cards implements CardTools {
  new(this.toolboxPath);
  final String toolboxPath;
  @override
  List<Json> cardsFor(List<String> names) =>
      cards.cardsFor(names, path: toolboxPath, load: loadToolbox);
  @override
  List<String> validate(String slug, List<Json> found) =>
      cardErrors(slug, found);
  @override
  Future<String> deliver(String slug, List<Json> found) =>
      throw StateError('a dry run delivers nothing');
}

/// The seams of one session under [root].
class E2eHost implements HostDeps {
  /// Writes the toolbox and the answer key.
  new(this.root) {
    put('$root/toolbox.json', _toolbox);
    put('$root/answer_key.json', _answers);
  }

  /// The test's home folder.
  final String root;

  /// Haiku's answers, in order.
  final List<Json> script = [
    {'grade': 'fail', 'feedback': 'Say what the space limit rules out.'},
    {'grade': 'partial', 'feedback': 'Now say what that forces.'},
    {'grade': 'fail', 'feedback': 'Name the limit first.'},
    {
      'verdict': 'incomplete',
      'missing': ['self-inverse'],
    },
    {'verdict': 'pass', 'missing': <String>[]},
    {'grade': 'pass', 'feedback': ''},
  ];

  /// The session files.
  late final SessionLogs logs = SessionLogs(
    '$root/sessions',
    clock: DateTime.now,
  );

  @override
  late final Models models = Models(
    claude: (args, prompt, {required timeout}) async => {
      'result': jsonEncode(script.removeAt(0)),
    },
    limitHit: (reply) => false,
    free: (messages, {required timeout}) async =>
        throw const SocketException('no free model in a test'),
  );
  @override
  Toolbox box() => loadToolboxSafe('$root/toolbox.json');
  @override
  Map<String, Answer> answers() => loadAnswers('$root/answer_key.json');
  @override
  Future<(String, String)?> fetch(String slug) async =>
      ('Missing Number', _statement);
  @override
  Future<Json> runCode(String code, String statement) =>
      node.runCode(code, statement);
  @override
  bool get cardsDryRun => true;
  @override
  CardTools get cardTools => _Cards('$root/toolbox.json');
  @override
  GateRules get gateRules => _Rules(models);
  @override
  GateLog logAt(String path) => _Log(logs, path);
  @override
  String logPath(String slug, DateTime day) => logs.path(slug);
  @override
  String? clusterOf(String slug) => 'bit-cancellation';
}
