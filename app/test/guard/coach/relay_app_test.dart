// The relay assembled: chat, coach, phone link and app over fakes. Grading and
// the turns are a fake CoachFlow; nothing leaves loopback.
import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/relay_app.dart';
import 'package:leetcode_guard/guard/coach/relay_chat.dart';
import 'package:leetcode_guard/guard/coach/relay_coach.dart';
import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_probe.dart';
import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/relay_sse.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';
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
      chat: CoachChat(startLocal: local ?? _noLocal),
      probe: AcceptedProbe(
        () async => answer ?? const SolveProbe.unknown('off'),
        every: 0,
      ),
      stateDir: dir,
      clockMs: () => 5000,
    );

LocalTurns _noLocal({
  required String statement,
  required List<ChatMessage> history,
  required Future<LocalReply> Function(List<ChatMessage>) chat,
  required List<String> Function(String, List<String>) leakGuard,
}) => Local((_) async => 'local');

Request request(String kind, int n, [Json body = const {'session': sid}]) =>
    Request(rid(n), kind, dev, body, 'desktop');

void main() {
  setUp(() {
    logs.clear();
    catchLog();
  });

  test('a coach turn: claude, then the local model on a limit', () async {
    var reply = <String, Object?>{'session_id': 'c1', 'result': 'hi'};
    final args = <List<String>>[];
    var local = Local((_) async => 'kept\n```cards\n{}```');
    var clock = 0.0;
    final chat = CoachChat(
      ask: (a, prompt, {timeout, env = const {}}) async {
        args.add(a);
        expect(env['LEETCODE_COACH_CLUSTER'], 'bits');
        return reply;
      },
      localChat: (messages, {timeout = Duration.zero}) async =>
          const LocalReply(text: 'x', seconds: 0, promptTokens: 0),
      startLocal:
          ({
            required statement,
            required history,
            required chat,
            required leakGuard,
          }) {
            expect(statement, 'missing-number');
            return Local((text) async {
              await chat(history);
              return await local.reply(text);
            });
          },
      monotonicS: () => clock,
      model: 'opus',
    );
    final session = newSession('log');
    expect(await chat.open(session), 'hi');
    expect(await chat.turn(session, 'more'), 'hi');
    expect(args.last, ['--model', 'opus', '--resume', 'c1']);
    reply = {'is_error': true, '_stderr': 'boom'};
    await expectLater(
      chat.turn(session, 'x'),
      throwsA(isA<CoachError>().having((e) => e.code, 'code', 'model_error')),
    );
    reply = {'api_error_status': 429, 'result': 'resets 5pm '};
    session.statement = 'missing-number';
    expect(await chat.turn(session, 'x'), 'kept');
    expect(session.local, isTrue);
    expect(await chat.turn(session, 'y'), 'kept');
    for (final error in <Object>[
      const ModelDown('URLError', 'down'),
      const ContextOverflow('big'),
      const SocketException('gone'),
    ]) {
      local = Local(
        (_) async => Error.throwWithStackTrace(error, StackTrace.empty),
      );
      await expectLater(
        chat.turn(session, 'z'),
        throwsA(
          isA<CoachError>().having((e) => e.extra, 'extra', {
            'reason': 'claude usage limit',
            'resets_at': null,
          }),
        ),
      );
    }
    final unread = newSession('log')..local = true;
    local = Local((_) async => 'fresh');
    expect(await chat.turn(unread, 'x'), 'fresh');
    chat.deadline = 20;
    clock = 10;
    expect(chat.budget, throwsA(isA<CoachError>()));
    expect(coachModel({}), 'opus');
    expect(coachModel({'LEETCODE_MODEL': 'm'}), 'm');
  });

  test('the coach runs requests, ticks and restores', () async {
    final dir = tempHome().home;
    const accepted = SolveProbe.known([], 'ok');
    final coach = Coach(deps(dir, answer: accepted));
    final seen = <int>[];
    coach.listeners.add((state, _) => seen.add(state['rev']! as int));
    expect(coach.state()['session'], isNull);
    expect(coach.chatAfter(null), isEmpty);
    await coach.tick();
    expect((await coach.handle(request('chat', 1)))['ok'], isFalse);
    await coach.handle(request('session_start', 2, {'slug': 'x'}));
    expect(coach.chatAfter('m0000').keys, ['m0001']);
    for (final (n, kind) in [(3, 'hint'), (4, 'reveal')]) {
      expect((await coach.handle(request(kind, n)))['data'], {'text': kind});
    }
    final said = {'session': sid, 'text': 'fail'};
    expect((await coach.handle(request('chat', 5, said)))['retry'], isTrue);
    await coach.handle(request('run_code', 6, {'session': sid, 'code': 'c'}));
    await coach.handle(request('grade_step', 7, {'session': sid, 'step': 1}));
    for (var step = 1; step < 4; step++) {
      coach.session!.logEvent('grade', {'step': step, 'grade': 'pass'});
    }
    coach.publish();
    await coach.tick();
    expect(coach.session!.probe, 'not_yet');
    expect(Coach(deps(dir)).session?.sid, sid);
    await coach.handle(request('session_end', 8));
    expect(coach.session!.endReason, 'ended');
    expect(seen, isNotEmpty);
    await coach.tick();
  });

  test('runRelay serves both inputs and stops with 0', () async {
    final rtdb = FakeRtdb();
    await rtdb.start();
    rtdb.nodes['requests'] = {
      rid(1): {
        'req': {
          'kind': 'session_start',
          'dev': dev,
          'body': <String, Object?>{},
        },
      },
      'bad': {'req': 1},
      rid(2): {'req': 1},
      rid(3): {'req': <String, Object?>{}, 'result': '{}'},
    };
    final dir = tempHome().home;
    final signal = StreamController<Object?>();
    Relay? relay;
    final code = runRelay(
      host: Host(),
      startLocal: _noLocal,
      probe: () async => const SolveProbe.unknown('off'),
      environment: {
        relayDirEnv: dir,
        relayPortEnv: '0',
        relayRtdbEnv: rtdb.url,
      },
      signals: [signal.stream],
      started: (r) => relay = r,
    );
    await until(() => relay?.phone != null);
    await until(() => rtdb.calls.contains('DELETE requests/${rid(3)}'));
    expect(rtdb.nodes.keys, containsAll(['state', 'heartbeat']));
    expect(relay!.heartbeat()['version'], 1);
    signal
      ..add(null)
      ..add(null);
    expect(await code, 0);
    await signal.close();
  });

  test('a taken port is exit 1', () async {
    final taken = await ServerSocket.bind(relayHost, 0);
    addTearDown(taken.close);
    final code = await runRelay(
      host: Host(),
      startLocal: _noLocal,
      probe: () async => const SolveProbe.unknown('off'),
      environment: {
        relayDirEnv: tempHome().home,
        relayPortEnv: '${taken.port}',
      },
    );
    expect(code, 1);
  });

  test('the phone routes events, the sign-in retries, a cancel', () async {
    final rtdb = FakeRtdb()..cancel = true;
    await rtdb.start();
    final relay = Relay(
      deps(tempHome().home),
      port: 0,
      paceSeconds: 0,
      tickEvery: 0.01,
      beatEvery: 0.01,
      rescanEvery: 0.02,
    );
    await relay.start();
    var tries = 0;
    await relay.connectPhone(() async {
      if (tries++ == 0) throw const SocketException('offline');
      return Rtdb(rtdb.url, () async => fakeIdToken);
    }, wait: (s) async {});
    final phone = relay.phone!;
    final start = {
      'kind': 'session_start',
      'dev': dev,
      'body': {'slug': 'missing-number'},
    };
    phone
      ..consider(rid(4), {'req': start})
      ..consider(rid(5), {
        'req': {'kind': 'nope', 'dev': dev, 'body': <String, Object?>{}},
      });
    await until(() => rtdb.nodes.containsKey('requests/${rid(4)}/result'));
    await until(() => rtdb.nodes.containsKey('chat'));
    phone.consider(rid(4), {'req': start});
    rtdb.nodes['requests'] = [1];
    await phone.rescan();
    rtdb.nodes['requests'] = {
      rid(4): {'req': start, 'result': '{}'},
    };
    await phone.rescan();
    // The stream's other two shapes: a patch below `requests`, and one node.
    phone
      ..onEvent(Event('patch', '/', {'${rid(6)}/req': start}))
      ..onEvent(Event('put', '/${rid(7)}', {'req': start}))
      ..onEvent(Event('put', '/${rid(8)}/req', start));
    for (final n in [6, 7, 8]) {
      await until(() => rtdb.nodes.containsKey('requests/${rid(n)}/result'));
    }
    await until(() => phone.outbox.pending().isEmpty);
    await relay.stop();
    await rtdb.server.close(force: true);
    await phone.rescan();
  });

  test('a crashed loop is logged, and a stop ends the sign-in wait', () async {
    final logged = catchLog();
    final relay = Relay(
      deps(tempHome().home, answer: const SolveProbe.known([], 'ok')),
      port: 0,
      tickEvery: 0.01,
    );
    // Only built, never started: the default port belongs to the real relay.
    expect(Relay(deps(tempHome().home)).started, 5000);
    await relay.coach.handle(request('session_start', 1, {'slug': 'x'}));
    for (var step = 1; step < 4; step++) {
      relay.coach.session!.logEvent('grade', {'step': step, 'grade': 'pass'});
    }
    relay.coach.publish();
    relay.coach.listeners.add((_, _) => throw StateError('boom'));
    final linking = relay.connectPhone(
      () async => throw const SocketException('offline'),
    );
    await relay.start();
    await until(() => logged.join().contains('relay loop tick died'));
    await relay.stop();
    await linking;
    expect(relay.phone, isNull);
    expect(logged.join(), contains('phone path retries in 5s'));
  });

  test('makeRtdb signs in from the cache', () async {
    final files = tempHome();
    put('${files.home}/.config/crdt-sync/firebase.json', {
      'apiKey': 'k',
      'databaseUrl': 'https://db.invalid',
      'email': 'e@x',
      'projectId': 'p',
      'uid': 'u',
    });
    put('${files.home}/.config/$relayAppName/firebase_auth.json', {
      'id_token': 'i',
      'refresh_token': 'r',
      'expires_at': '2999-01-01T00:00:00+00:00',
    });
    final rtdb = await makeRtdb(files, environment: {});
    addTearDown(rtdb.close);
    expect(rtdb.url(''), startsWith('https://db.invalid/'));
    final found = await makeRtdb(null, environment: {'HOME': files.home});
    addTearDown(found.close);
    expect(found.url(''), rtdb.url(''));
  });
}
