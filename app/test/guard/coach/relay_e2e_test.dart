// A whole session on the assembled relay (`tests/_relay_flow.py`,
// `test_relay_e2e.py`): the real turns, grading, gate, session log, card
// builder and node, over HTTP on port 0 with a fake RTDB. Only the models, the
// statement, the Accepted probe and the card delivery are fakes.
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/relay_app.dart';
import 'package:leetcode_guard/guard/coach/relay_chat.dart';
import 'package:leetcode_guard/guard/coach/relay_coach.dart';
import 'package:leetcode_guard/guard/coach/relay_probe.dart';
import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/submission.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';
import 'relay_e2e_host.dart';
import 'relay_rtdb_fakes.dart';

const _dev = '0f8c2a10-1111-4222-8333-444455556666';
const _opener = "Let's start. What limit binds here?\n<!-- rung:H0 -->";
const _hint = 'What happens to a value combined with itself?\n<!-- rung:H1 -->';
const _code =
    'var missingNumber = function(nums) {\n  let x = nums.length;\n'
    '  for (let i = 0; i < nums.length; i++) x ^= i ^ nums[i];\n'
    '  return x;\n};';

/// The app's side of the loopback API.
class _App {
  new(this.port);
  final int port;
  final HttpClient _client = HttpClient();
  int _sent = 0;

  Future<(int, Json)> http(String method, String path, [Object? body]) async {
    final request = await _client.open(method, '127.0.0.1', port, path);
    if (body != null) {
      request.headers.contentType = ContentType.json;
      // Without a length the body goes chunked, which neither server reads.
      final bytes = utf8.encode(jsonEncode(body));
      request
        ..contentLength = bytes.length
        ..add(bytes);
    }
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    return (response.statusCode, jsonDecode(text) as Json);
  }

  /// Sends one request and polls until its result, as the app does.
  Future<Json> send(String kind, [Json body = const {}]) async {
    final id = rid(++_sent);
    final (status, got) = await http('POST', '/coach/requests', {
      'rid': id,
      'kind': kind,
      'dev': _dev,
      'body': body,
    });
    if (status == 200) return got;
    expect(status, 202, reason: '$got');
    for (var i = 0; i < 1500; i++) {
      final (_, polled) = await http('GET', '/coach/requests/$id');
      if (polled['result'] case final Json result) return result;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('no result for $kind');
  }

  Future<Json> state() async => (await http('GET', '/coach/state')).$2;

  Future<Json> step(int n) async =>
      ((await state())['steps']! as List<Object?>)[n - 1]! as Json;

  void close() => _client.close(force: true);
}

void main() {
  test('a full session, from start to cards', () async {
    catchLog();
    final home = tempHome();
    final ledger = '${home.home}/.local/share/leetcode_guard/ledger.json';
    put(ledger, '{"entries": [{"k": "credit:1"}]}');
    final host = E2eHost(home.home);
    final prompts = <String>[];
    final replies = [_opener, 'Which limit did you pick, and why?', _hint];
    var solved = const SolveProbe.known([], 'ok');

    final relay = Relay(
      CoachDeps(
        host: host,
        flow: relayFlow,
        chat: CoachChat(
          ask: (args, prompt, {timeout, env = const {}}) async {
            prompts.add(prompt);
            return {'session_id': 'c1', 'result': replies.removeAt(0)};
          },
          startLocal: ({
            required statement,
            required history,
            required chat,
            required leakGuard,
          }) => throw StateError('claude never runs out here'),
        ),
        probe: AcceptedProbe(() async => solved, every: 0),
        stateDir: '${home.home}/relay',
        clockMs: () => DateTime.now().millisecondsSinceEpoch,
      ),
      port: 0,
      paceSeconds: 0,
      tickEvery: 0.02,
      beatEvery: 0.05,
      rescanEvery: 0.05,
    );
    await relay.start();
    addTearDown(relay.stop);
    final rtdb = FakeRtdb();
    await rtdb.start();
    await relay.connectPhone(
      () async => Rtdb(rtdb.url, () async => fakeIdToken),
    );
    final app = _App(relay.port);
    addTearDown(app.close);

    final start = await app.send('session_start', {'slug': 'missing-number'});
    expect(start['ok'], isTrue, reason: '$start');
    final sid = (start['data']! as Json)['session']! as String;
    expect((start['data']! as Json)['msg'], 'm0001');
    expect(prompts.single, '/leetcode missing-number');

    Future<Json> say(String kind, [Json body = const {}]) =>
        app.send(kind, {'session': sid, ...body});
    Future<Json> grade(int step, Json body) =>
        say('grade_step', {'step': step, ...body});
    Json data(Json result) {
      expect(result['ok'], isTrue, reason: '$result');
      return result['data']! as Json;
    }

    expect(
      (await app.send('session_start', {'slug': 'two-sum'}))['code'],
      'session_live',
    );
    expect((await grade(2, {'answer': 'x'}))['code'], 'step_locked');
    final tries = [
      for (var i = 0; i < 3; i++) data(await grade(1, {'answer': 'n <= 10^4'})),
    ];
    expect([for (final t in tries) t['grade']], ['fail', 'partial', 'fail']);
    expect([for (final t in tries) t['attempt']], [1, 2, 3]);
    expect([for (final t in tries) t['can_force']], [false, false, true]);
    expect(tries[0]['feedback'], 'Say what the space limit rules out.');
    expect(data(await grade(1, {'force': true})), {
      'step': 1,
      'forced': true,
      'next_step': 2,
    });

    final reply = data(await say('chat', {'text': 'Is it the memory limit?'}));
    expect(
      prompts[1],
      startsWith('[app: step 1 graded fail on try 1; step 1 open]'),
    );
    expect(
      prompts[1],
      contains('[app: step 1 continued without a pass on try 3; step 2 open]'),
    );
    expect(prompts[1], endsWith('Is it the memory limit?'));
    var (_, lines) = await app.http('GET', '/coach/chat?after=m0001');
    expect(
      (lines[reply['msg']]! as Json)['text'],
      'Which limit did you pick, and why?',
    );

    final early = await say('chat', {'text': 'const seen = new Set();'});
    expect(early['code'], 'phase_locked');
    expect(early['note'], contains('requirement list'));
    expect((await say('run_code', {'code': _code}))['code'], 'phase_locked');
    final partial = data(
      await grade(2, {'answer': 'constant space, one pass'}),
    );
    expect(partial['grade'], 'partial');
    expect(partial['feedback'], contains('self-inverse'));
    expect(data(await grade(2, {'answer': 'self-inverse, commutative'})), {
      'step': 2,
      'grade': 'pass',
      'feedback': '',
      'attempt': 2,
      'can_force': false,
      'via': 'haiku',
      'next_step': 3,
    });

    final third = await app.state();
    expect(third['step'], 3);
    expect(
      {
        for (final e in third['toolbox']! as List<Object?>)
          (e! as Json)['name'],
      },
      {'XOR', 'hash map', 'sum formula'},
    );
    expect(jsonEncode(third['steps']), isNot(contains('XOR')));
    final wrong = data(
      await grade(3, {
        'picks': ['hash map'],
      }),
    );
    expect(wrong['grade'], 'fail');
    expect(wrong['feedback'], isNot(contains('XOR')));
    expect(wrong['feedback'], contains('self-inverse'));
    final right = data(
      await grade(3, {
        'picks': ['XOR'],
      }),
    );
    expect(right['next_step'], 4);

    expect(data(await say('hint'))['rung'], 'H1');
    expect((await app.state())['rung'], 'H1');
    final ran = data(await say('run_code', {'code': _code}));
    expect(ran['error'], isNull);
    expect(
      [for (final e in ran['examples']! as List<Object?>) (e! as Json)['ok']],
      [true, true, true],
    );

    Future<void> probed(String want) async {
      for (var i = 0; i < 500; i++) {
        if ((await app.step(4))['probe'] == want) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      fail('the probe never said $want');
    }

    await probed('not_yet');
    expect((await grade(5, {'answer': 'x'}))['code'], 'step_locked');
    expect((await grade(4, {'force': true}))['code'], 'cannot_force');
    solved = SolveProbe.known([
      AcSubmission(
        id: '1',
        title: 'Missing Number',
        slug: 'missing-number',
        timestamp: relay.coach.session!.started ~/ 1000 + 5,
        lang: 'javascript',
      ),
    ], 'ok');
    await probed('accepted');
    expect((await app.step(4))['status'], 'passed');
    expect((await app.step(5))['status'], 'open');

    final post = data(await grade(5, {'answer': 'pairs cancel out'}));
    expect(post['grade'], 'pass');
    expect(post['cards'], {'built': 1, 'deck': 'LeetCode', 'error': null});
    expect(post['next_step'], isNull);
    final done = await app.state();
    expect((done['session']! as Json)['end_reason'], 'done');
    expect((await say('chat', {'text': 'thanks'}))['code'], 'not_live');

    final log = relay.coach.session!.log;
    final events = readSession(log);
    List<Json> named(String name) => [
      for (final e in events)
        if (e['event'] == name) e,
    ];
    expect(named('grade'), hasLength(10));
    expect([...named('grade'), ...named('chat')].map((e) => e['sid']).toSet(), {
      sid,
    });
    expect(named('rung').last['rung'], 'H1');
    final last = {for (final e in named('grade')) e['step']: e};
    expect(
      {
        for (final n in [1, 2, 3, 4, 5]) n: last[n]!['grade'],
      },
      {1: 'fail', 2: 'pass', 3: 'pass', 4: 'pass', 5: 'pass'},
    );
    expect(last[1]!['forced'], isTrue);
    (_, lines) = await app.http('GET', '/coach/chat');
    expect(File(log).readAsStringSync(), isNot(contains(designRule)));
    expect(jsonEncode(lines), isNot(contains(designRule)));
    expect(File(ledger).readAsStringSync(), '{"entries": [{"k": "credit:1"}]}');
    expect(host.script, isEmpty);
    expect(replies, isEmpty);

    final (status, beat) = await app.http('GET', '/coach/heartbeat');
    expect(status, 200);
    expect(beat['state_rev'], relay.coach.rev);
    expect(beat['version'], 1);
    expect(beat, isNot(contains('busy')));

    // The phone sees the same session, and asks over RTDB.
    rtdb.nodes['requests'] = {
      rid(900): {
        'req': {
          'kind': 'chat',
          'dev': _dev,
          'body': {'session': sid, 'text': 'still there?'},
        },
      },
    };
    await until(() => rtdb.nodes.containsKey('requests/${rid(900)}/result'));
    await until(() => relay.phone!.outbox.pending().isEmpty);
    final answered = jsonDecode(
      rtdb.nodes['requests/${rid(900)}/result']! as String,
    ) as Json;
    expect(answered['code'], 'not_live');
    expect(jsonDecode(rtdb.nodes['state']! as String), await app.state());
    expect((rtdb.nodes['chat']! as Json).keys.toSet(), lines.keys.toSet());
  });
}
