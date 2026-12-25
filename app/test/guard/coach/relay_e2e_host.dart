// The host of the end-to-end test: the real seams of the program; only the
// models and the statement are fakes.
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/anki_connect.dart';
import 'package:leetcode_guard/guard/coach/make_cards.dart';
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/wiring.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/shipped.dart';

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

const Map<String, Object> _clusters = {
  'clusters': {
    'bit-cancellation': [
      {'slug': 'missing-number'},
    ],
  },
};

/// Haiku's answers, in order.
List<Json> _script() => [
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

/// The seams of one session under a test folder.
class E2eHost extends CoachSeams {
  /// Writes the toolbox, the answer key and the clusters under `root`.
  factory(String root) {
    final shipped = Shipped(root);
    put(shipped.toolbox, _toolbox);
    put(shipped.answerKey, _answers);
    put(shipped.clusters, _clusters);
    final script = _script();
    String toolbox() => toolboxFile(root, shipped);
    return E2eHost._(
      script,
      models: Models(
        claude: (args, prompt, {required timeout}) async => {
          'result': jsonEncode(script.removeAt(0)),
        },
        limitHit: (reply) => false,
        free: (messages, {required timeout}) async =>
            throw const SocketException('no free model in a test'),
      ),
      logs: SessionLogs('$root/sessions', clock: DateTime.now),
      toolbox: toolbox,
      answerKey: shipped.answerKey,
      clusters: shipped.clusters,
      cardTools: CoachCards(
        toolbox,
        CardDelivery(
          folder: '$root/cards',
          anki: AnkiConnect(
            (body) => throw StateError('a dry run delivers nothing'),
          ),
          rules: cardRules,
        ),
      ),
    );
  }

  const new _(
    this.script, {
    required super.models,
    required super.logs,
    required super.toolbox,
    required super.answerKey,
    required super.clusters,
    required super.cardTools,
  }) : super(cardsDryRun: true, fetcher: _fetch);

  /// The answers Haiku has not given yet.
  final List<Json> script;

  static Future<(String, String)?> _fetch(String slug) async =>
      ('Missing Number', _statement);
}
