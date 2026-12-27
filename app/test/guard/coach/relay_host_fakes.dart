// The coach host, session and flow that the relay tests share.
import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/relay_chat.dart';
import 'package:leetcode_guard/guard/coach/relay_coach.dart';
import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_probe.dart';
import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';

import 'relay_rtdb_fakes.dart';

class Log implements GateLog {
  new(this.path);
  @override
  final String path;
  final List<Json> lines = [];
  @override
  void append(String event, [Json fields = const {}]) =>
      lines.add({'event': event, ...fields});
  @override
  List<Json> events() => lines;
  @override
  bool hasCode() => false;
}

class Rules implements GateRules {
  @override
  bool isSql(String statement) => false;
  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Host implements HostDeps {
  @override
  Toolbox box() => const Toolbox();
  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Local implements LocalTurns {
  new(this.reply);
  Future<String> Function(String text) reply;
  @override
  Future<String> respond(String text) => reply(text);
}

final logs = <String, Log>{};
const sid = '20261023-170448-5b71';
const dev = '0f8c2a10-1111-4222-8333-444455556666';

Session newSession(String log) => Session(
  sid: sid,
  slug: 'missing-number',
  title: 'Missing Number',
  url: 'u',
  cluster: 'bits',
  log: log,
  started: 1000,
  transport: 'desktop',
  dev: dev,
  gate: PhaseGate(
    log: logs.putIfAbsent(log, () => Log(log)),
    toolbox: const Toolbox(),
    source: () async => 'missing-number',
    rules: Rules(),
  ),
);

final flow = CoachFlow(
  start: (coach, req) async {
    coach.session = newSession('log')
      ..logEvent('session_start')
      ..add('coach', 'chat', 'hello', 1);
    return {'sid': sid};
  },
  chat: (coach, session, text) async {
    if (text == 'fail') {
      throw const CoachError('no', code: 'model_error', retry: true);
    }
    session.add('kuhy', 'chat', text, 2);
    return {'text': text};
  },
  runCode: (coach, session, code) async => {'code': code},
  gradeStep: (coach, session, body) async => {'step': body['step']},
  gateFor: (coach, log, slug) => newSession(log).gate,
);

CoachDeps deps(String dir, {SolveProbe? answer, LocalStart? local}) =>
    CoachDeps(
      host: Host(),
      flow: flow,
      chat: CoachChat(startLocal: local ?? noLocal),
      probe: AcceptedProbe(
        () async => answer ?? const SolveProbe.unknown('off'),
        every: 0,
      ),
      stateDir: dir,
      clockMs: () => 5000,
    );

LocalTurns noLocal({
  required String statement,
  required List<ChatMessage> history,
  required Future<LocalReply> Function(List<ChatMessage>) chat,
  required List<String> Function(String, List<String>) leakGuard,
}) => Local((_) async => 'local');

Request request(String kind, int n, [Json body = const {'session': sid}]) =>
    Request(rid(n), kind, dev, body, 'desktop');
