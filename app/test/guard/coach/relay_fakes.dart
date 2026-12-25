/// Fakes shared by the relay step tests.
library;

import 'package:leetcode_guard/guard/coach/answer_key.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/shape.dart' as shape;
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';

import '../golden.dart';

/// The toolbox and answer key of the goldens.
final Json data = golden('coach_relay_data').first as Json;

/// Strings of a JSON list.
List<String> strings(Object? value) => [...(value! as List).cast<String>()];

/// The goldens' toolbox.
final box = Toolbox(
  entries: [
    for (final e in (data['box']! as Json)['entries']! as List)
      if (e case [final String name, final List<Object?> a, final Object? p])
        Entry(name, aliases: strings(a), properties: strings(p)),
  ],
  properties: ((data['box']! as Json)['properties']! as Json).cast(),
);

/// The goldens' answer key.
final Map<String, Answer> keys = {
  for (final MapEntry(:key, :value) in (data['keys']! as Json).entries)
    if (value case final Json raw)
      key: Answer(
        designRule: raw['design_rule']! as String,
        entries: strings(raw['entries']),
        alsoAccepted: strings(raw['also_accepted']),
        keyRequirements: strings(raw['key_requirements']),
        postmortemPoints: strings(raw['postmortem_points']),
      ),
};

/// A session log in memory.
class FakeLog implements GateLog {
  /// A log at [path] that holds [rows].
  new(this.path, [List<Json>? rows]) : rows = rows ?? [];

  @override
  final String path;

  /// Every event.
  final List<Json> rows;

  @override
  void append(String event, [Json fields = const {}]) =>
      rows.add({'event': event, ...fields});

  @override
  List<Json> events() {
    final start = rows.lastIndexWhere((e) => e['event'] == 'session_start');
    return rows.sublist(start < 0 ? 0 : start);
  }

  @override
  bool hasCode() => events().any((e) => e['event'] == 'code');
}

final _rung = RegExp(r'<!--\s*rung:\s*(H[0-3])\s*-->');

/// The gate rules, from the ported modules.
class Rules implements GateRules {
  /// Rules that ask [models].
  const new(this.models);

  /// Who judges.
  final Models models;

  @override
  bool isSql(String statement) => shape.isSql(statement);

  @override
  ReqCheck shapeCheck(String block) => _check(shape.checkShape(block));

  @override
  Future<ReqCheck> reqCheck(
    String statement,
    String block,
    Toolbox box,
  ) async => _check(await checkReq(models, statement, block, box));

  @override
  Future<bool> looksLikeCode(String block) =>
      throw StateError('the caller already decided');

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
  (String, String?) splitRung(String text) {
    final rungs = _rung.allMatches(text).toList();
    if (rungs.isEmpty) return (text, null);
    return (pyStrip(text.replaceAll(_rung, '')), rungs.last[1]);
  }

  static ReqCheck _check(Check c) =>
      (verdict: c.verdict, missing: c.missing, via: c.via);
}

/// Models that answer from [ask], with no free chain.
Models fakeModels(ModelAsk ask) => Models(
  claude: (_, _, {required timeout}) async => throw StateError('no claude'),
  limitHit: (_) => false,
  free: (_, {required timeout}) async => throw const FormatException('down'),
  model: ask,
);

/// A model that gives [replies] in turn and records what it was asked.
ModelAsk scripted(List<Object?> replies, List<Json> calls) {
  final left = [...replies];
  return (system, prompt, schema) async {
    calls.add({'system': system, 'prompt': prompt});
    final reply = left.isEmpty ? null : left.removeAt(0);
    if (reply == 'raise') throw const FormatException('model down');
    return reply;
  };
}
