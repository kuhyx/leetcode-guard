/// The gate's two seams of a coach session, the log and the rules, over
/// `session_log`, `shape` and `req_check` (`leetcode_coach/relay/coach.py`).
library;

import 'package:leetcode_guard/guard/coach/local_prompt.dart' as local;
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/shape.dart' as shape;
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';

/// The session log at one path (`session_log`).
class CoachLog implements GateLog {
  /// The log at [path], written by [logs].
  const new(this.logs, this.path);

  /// Stamps and writes the lines.
  final SessionLogs logs;

  @override
  final String path;

  @override
  void append(String event, [Json fields = const {}]) =>
      logs.append(path, event, fields);

  @override
  List<Json> events() => currentSession(readSession(path));

  @override
  bool hasCode() => events().any((e) => e['event'] == 'code');
}

ReqCheck _record(Check c) =>
    (verdict: c.verdict, missing: c.missing, via: c.via);

/// The gate's questions, answered by `shape` and `req_check`.
class CoachRules implements GateRules {
  /// Rules that ask [models] when the patterns cannot tell.
  const new(this.models);

  /// Who judges.
  final Models models;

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
  Future<bool> looksLikeCode(String block) => lookForCode(models, block);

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

/// `req_check.looks_like_code`, under a name the method above does not hide.
const Future<bool> Function(Models, String) lookForCode = looksLikeCode;
