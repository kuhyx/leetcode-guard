import 'dart:convert';

import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';

const _box = Toolbox(
  entries: [
    Entry('Hash Map', aliases: ['dictionary'], properties: ['lookup']),
  ],
  properties: {'lookup': 'find by key'},
);

class _Log implements GateLog {
  final written = <Json>[];

  @override
  String get path => '/tmp/s.jsonl';

  @override
  void append(String event, [Json fields = const {}]) =>
      written.add(jsonDecode(jsonEncode({'event': event, ...fields})) as Json);

  @override
  List<Json> events() => written;

  @override
  bool hasCode() => written.any((e) => e['event'] == 'code');
}

final _rung = RegExp(r'<!--\s*rung:\s*(H[0-3])\s*-->');

class _Rules implements GateRules {
  new(Map<String, Object?> row)
    : sql = row['sql']! as bool,
      isCode = row['is_code']! as bool,
      checks = [...(row['checks']! as List).cast<String>()];

  final bool sql;
  final bool isCode;
  final List<String> checks;

  ReqCheck _next() {
    final verdict = checks.removeAt(0);
    return (
      verdict: verdict,
      missing: [
        if (verdict == 'incomplete') ...['lookup', 'order'],
      ],
      via: 'haiku',
    );
  }

  @override
  bool isSql(String statement) => sql;

  @override
  ReqCheck shapeCheck(String block) => _next();

  @override
  Future<ReqCheck> reqCheck(
    String statement,
    String block,
    Toolbox box,
  ) async => _next();

  @override
  Future<bool> looksLikeCode(String block) async => isCode;

  @override
  String reqNote(
    ReqCheck result,
    int tries, {
    required bool forced,
    required int limit,
    required Toolbox box,
  }) =>
      'note ${result.verdict} $tries ${forced ? 'True' : 'False'} $limit '
      '${box.entries.length}';

  @override
  String refusal(int tries, int limit, {required bool sql}) =>
      'refused $tries $limit ${sql ? 'True' : 'False'}';

  @override
  (String, String?) splitRung(String text) {
    final rungs = _rung.allMatches(text).toList();
    if (rungs.isEmpty) return (text, null);
    return (text.replaceAll(_rung, '').trim(), rungs.last[1]);
  }
}

Future<Object?> _step(PhaseGate gate, List<dynamic> step) async {
  switch (step) {
    case ['screen' || 'verdict', final String block]:
      final got = await gate.screen(
        block,
        isCode: step[0] == 'verdict' ? true : null,
      );
      return [got.sent, got.note];
    case ['refusal']:
      return await gate.refusalNote();
    case ['reply', final String text]:
      return gate.afterReply(text);
    case ['leaks', final String reply, final List<dynamic> users]:
      return gate.leaks(reply, users.cast<String>());
  }
  throw StateError('$step');
}

void main() {
  final rows = golden('coach_phase').cast<Map<String, dynamic>>();

  test('the regex verdict', () {
    for (final row in rows.where((r) => r.containsKey('block'))) {
      final block = row['block'] as String;
      expect(regexVerdict(block), row['code'], reason: jsonEncode(block));
    }
  });

  test('the requirement phase', () {
    for (final row in rows.where((r) => r.containsKey('accepted'))) {
      final events = (row['events'] as List).cast<Json>();
      final state = reqState(events);
      expect(
        [state.accepted, state.forced, state.tries, state.open],
        [row['accepted'], row['forced'], row['tries'], row['open']],
        reason: jsonEncode(events),
      );
      expect(step2Attempts(events), row['attempts']);
    }
  });

  test('whole exchanges', () async {
    for (final row in rows.where((r) => r.containsKey('steps'))) {
      final log = _Log();
      var fetches = 0;
      final gate = PhaseGate(
        log: log,
        toolbox: _box,
        rules: _Rules(row),
        source: () async {
          fetches++;
          return 'statement';
        },
      );
      final answers = [
        for (final step in row['steps'] as List)
          await _step(gate, step as List),
      ];
      final reason = jsonEncode(row['steps']);
      expect(answers, row['answers'], reason: reason);
      expect(log.written, row['events'], reason: reason);
      expect(fetches, row['fetches'], reason: reason);
    }
  });

  test('a gate opened for a problem', () async {
    for (final (fetched, statement) in [
      ('text', 'text'),
      ('', 'slug of p'),
      (null, 'slug of p'),
    ]) {
      final gate = PhaseGate.open(
        'p',
        log: _Log(),
        toolbox: _box,
        rules: _Rules({'sql': false, 'is_code': false, 'checks': <String>[]}),
        fetch: (_) async => fetched,
        slug: (problem) => 'slug of $problem',
      );
      expect(await gate.statement(), statement);
      expect(gate.environment, {sessionLogVariable: '/tmp/s.jsonl'});
    }
  });
}
