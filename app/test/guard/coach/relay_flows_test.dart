import 'dart:convert';
import 'dart:math';

import 'package:leetcode_guard/guard/coach/answer_key.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/relay_cards.dart';
import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/relay_grading.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/relay_turns.dart';
import 'package:leetcode_guard/guard/coach/relay_turns.dart' as turns;
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import 'relay_fakes.dart';

class _Host implements CoachHost, HostDeps, CoachVoice, CardTools {
  new(this.flow, this.cluster)
    : replies = [
        ...(flow['replies'] as List? ?? const []).cast<String>(),
        'r1',
        'r2',
        'r3',
        'r4',
      ],
      fetches = [...flow['fetches'] as List? ?? const []],
      runs = [...(flow['runs'] as List? ?? const []).cast<Json>()];

  final Json flow;
  final String? cluster;
  final List<String> replies;
  final List<Object?> fetches;
  final List<Json> runs;
  final List<Json> calls = [];
  final List<String> sent = [];
  final Map<String, FakeLog> logs = {};
  int clock = 1700000000000;
  int published = 0;

  late final Models _models = () {
    final queues = {
      for (final kind in ['graded', 'checked', 'coded'])
        kind: scripted(flow[kind] as List? ?? const [], calls),
    };
    return fakeModels((system, prompt, schema) {
      final kind = system.startsWith('You grade')
          ? 'graded'
          : system == codeSystem
          ? 'coded'
          : 'checked';
      return queues[kind]!(system, prompt, schema);
    });
  }();

  @override
  Session? session;

  @override
  HostDeps get deps => this;

  @override
  CoachVoice get chat => this;

  @override
  Models get models => _models;

  @override
  Toolbox box() => _box;

  @override
  Map<String, Answer> answers() => keys;

  @override
  Future<(String, String)?> fetch(String slug) async {
    if (fetches.isEmpty) return null;
    return switch (fetches.removeAt(0)) {
      [final String title, final String text] => (title, text),
      _ => null,
    };
  }

  @override
  Future<Json> runCode(String code, String statement) async => {
    ...runs.removeAt(0),
    'seen': [code, statement],
  };

  @override
  bool get cardsDryRun => flow['dry'] as bool? ?? true;

  @override
  CardTools get cardTools => this;

  @override
  List<Json> cardsFor(List<String> names) => [
    {'front': 'f1', 'back': 'b1'},
    {'front': 'f2', 'back': 'b2'},
  ];

  @override
  List<String> validate(String slug, List<Json> cards) => const [];

  @override
  Future<String> deliver(String slug, List<Json> cards) async => 'delivered';

  @override
  GateRules get gateRules => Rules(_models);

  @override
  GateLog logAt(String path) => logs.putIfAbsent(path, () => FakeLog(path));

  @override
  String logPath(String slug, DateTime day) => slug;

  @override
  String? clusterOf(String slug) => cluster;

  @override
  int now() => clock += 1000;

  @override
  void publish() => published++;

  @override
  PhaseGate gateFor(String log, String slug) => turns.gateFor(this, log, slug);

  @override
  void end(Session session, String reason) {
    session
      ..logEvent('session_end', {'reason': reason, 'at': now()})
      ..ended = now()
      ..endReason = reason;
  }

  @override
  Future<String> open(Session session) async => replies.removeAt(0);

  @override
  Future<String> turn(Session session, String text) async {
    sent.add(text);
    return replies.removeAt(0);
  }
}

final Toolbox _box = box;

Future<Json> _run(_Host host, List<Object?> op) async {
  switch (op) {
    case ['start', final String slug]:
      final out = await startSession(
        host,
        Request('r', 'session_start', 'dev1', {'slug': slug}, 'phone'),
        random: Random(1),
      );
      expect(out['session'], matches(r'^\d{8}-\d{6}-[0-9a-f]{4}$'));
      return {...out, 'session': 'SID'};
    case ['chat', final String text]:
      return await chatTurn(host, host.session!, text);
    case ['run', final String code]:
      return await runUserCode(host, host.session!, code);
    case ['accept']:
      host.session!.logEvent('grade', {
        'step': 4,
        'grade': 'pass',
        'via': 'accepted',
        'at': 1,
      });
      return {};
    case ['unlisted']:
      host.session!.logEvent('grade', {'step': 2, 'grade': 'pass', 'at': 1});
      return {};
    case [_, final Json body]:
      return await gradeStep(host, host.session!, body);
  }
  throw StateError('unknown op $op');
}

void main() {
  test("a gate with no statement is given the problem's slug", () async {
    final gate = turns.gateFor(_Host(const {}, null), 'log', 'two-sum');
    expect(await gate.statement(), 'two-sum');
  });

  test('turns and grading, as Python runs them', () async {
    for (final row in golden('coach_relay_flows').cast<Json>()) {
      catchLog();
      final flow = row['flow']! as Json;
      final name = flow['name'];
      final info = row['info'] as Json?;
      final host = _Host(flow, info?['cluster'] as String?);
      final ops = flow['ops']! as List;
      for (final (i, op) in ops.indexed) {
        Json out;
        try {
          out = {'result': await _run(host, op as List<Object?>)};
        } on CoachError catch (error) {
          out = {
            'error': error.message,
            'code': error.code,
            'retry': error.retry,
            'extra': error.extra,
          };
        }
        expect(
          jsonEncode(out),
          jsonEncode((row['outs']! as List)[i]),
          reason: '$name $i $op',
        );
      }
      final session = host.session;
      expect(host.calls, row['calls'], reason: '$name');
      expect(host.sent, row['sent'], reason: '$name');
      expect(host.published, row['published'], reason: '$name');
      final events = [
        for (final log in host.logs.values)
          for (final e in log.rows)
            {...e, if (e.containsKey('sid')) 'sid': 'SID'},
      ];
      expect(jsonEncode(events), jsonEncode(row['events']), reason: '$name');
      expect(jsonEncode(session?.chat), jsonEncode(row['chat']));
      expect(session?.notes, row['notes']);
      expect(
        jsonEncode(session == null ? null : {...session.info(), 'id': 'SID'}),
        jsonEncode(info),
      );
    }
  });
}
