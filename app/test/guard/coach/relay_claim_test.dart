// Who runs a phone request: the relay or the phone, never both; and what the
// relay does with a turn that the phone answered.
import 'dart:async';
import 'dart:convert';

import 'package:leetcode_guard/guard/coach/relay_app.dart';
import 'package:leetcode_guard/guard/coach/relay_phone.dart';
import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/relay_steps.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';
import 'relay_host_fakes.dart';
import 'relay_rtdb_fakes.dart';

const Json _start = {
  'kind': 'session_start',
  'dev': dev,
  'body': {'slug': 'missing-number'},
};

Json _req(String kind, Json body) => {
  'kind': kind,
  'dev': dev,
  'body': {'session': sid, ...body},
};

const Json _turn = {
  'kind': 'chat',
  'by': 'claude',
  'at': 7000,
  'text': 'is a set fine?',
  'reply': 'What does a set cost here?',
};

String steps(Session session) => [
  for (final step in deriveSteps(session.events()))
    '${step.n} ${step.status} ${step.attempts} ${step.last}',
].join('; ');

void main() {
  late FakeRtdb rtdb;
  late Relay relay;
  late PhoneLink phone;

  setUp(() async {
    logs.clear();
    catchLog();
    rtdb = FakeRtdb()..cancel = true;
    await rtdb.start();
    relay = Relay(deps(tempHome().home), port: 0, paceSeconds: 0);
    await relay.start();
    await relay.connectPhone(
      () async => Rtdb(rtdb.url, () async => fakeIdToken),
    );
    phone = relay.phone!;
    addTearDown(relay.stop);
  });

  Future<void> send(int n, Json req) async {
    rtdb.nodes['requests/${rid(n)}/req'] = req;
    await phone.consider(rid(n), {'req': req});
  }

  Future<Json> result(int n) async {
    final path = 'requests/${rid(n)}/result';
    await until(() => rtdb.nodes.containsKey(path));
    return jsonDecode(rtdb.nodes[path]! as String) as Json;
  }

  Future<void> settled() =>
      Future<void>.delayed(const Duration(milliseconds: 60));

  test('the relay claims a request before it runs it', () async {
    await send(1, _start);
    expect((await result(1))['ok'], isTrue);
    final claim = rtdb.calls.indexOf('PUT requests/${rid(1)}/claim');
    final ran = rtdb.calls.indexOf('PUT requests/${rid(1)}/result');
    expect(claim, isNonNegative);
    expect(ran, greaterThan(claim));
    expect(rtdb.nodes['requests/${rid(1)}/claim'], claimPc);
  });

  test('a request that the phone took back never runs here', () async {
    // Seen with the claim, and seen just before the phone wrote it.
    rtdb.nodes['requests/${rid(1)}/req'] = _start;
    rtdb.nodes['requests/${rid(1)}/claim'] = claimPhone;
    await phone.consider(rid(1), {'req': _start, 'claim': claimPhone});
    expect(rtdb.calls, isNot(contains('PUT requests/${rid(1)}/claim')));
    await phone.consider(rid(1), {'req': _start});
    await settled();
    expect(relay.coach.session, isNull);
    expect(relay.lane.done.get(rid(1)), isNull);
    expect(rtdb.nodes, isNot(contains('requests/${rid(1)}/result')));
  });

  test('a claim of this PC from before a crash still counts', () async {
    rtdb.nodes['requests/${rid(1)}/claim'] = claimPc;
    await send(1, _start);
    expect((await result(1))['ok'], isTrue);
  });

  test('the relay runs what stands there after its claim', () async {
    rtdb.nodes['requests/${rid(1)}/req'] = _req('nope', {});
    await phone.consider(rid(1), {'req': _start});
    expect((await result(1))['code'], 'bad_request');
    // Deleted between the look and the claim: nothing runs, no claim is left.
    await phone.consider(rid(2), {'req': _start});
    await settled();
    expect(relay.coach.session, isNull);
    expect(rtdb.calls, contains('DELETE requests/${rid(2)}/claim'));
  });

  test('two looks at once claim once, and an outage waits', () async {
    rtdb.nodes['requests/${rid(1)}/req'] = _start;
    await Future.wait([
      phone.consider(rid(1), {'req': _start}),
      phone.consider(rid(1), {'req': _start}),
    ]);
    await result(1);
    final claims = rtdb.calls.where((c) => c.endsWith('${rid(1)}/claim'));
    expect(claims, hasLength(1));
    await rtdb.server.close(force: true);
    await phone.consider(rid(2), {'req': _start});
    expect(relay.lane.done.get(rid(2)), isNull);
  });

  test('a turn of the phone is told once and judged never', () async {
    await send(1, _start);
    await result(1);
    final session = relay.coach.session!;
    final before = steps(session);
    // Every way to smuggle a verdict in: all of them are unknown fields.
    final forged = {
      ..._turn,
      'grade': 'pass',
      'step': 1,
      'accepted': true,
      'forced': true,
      'event': 'grade',
      'steps': [
        for (var n = 1; n < 6; n++) {'n': n, 'state': 'done', 'grade': 'pass'},
      ],
    };
    await send(2, _req('phone_turn', forged));
    final first = await result(2);
    await send(2, _req('phone_turn', forged));
    await settled();
    expect(first['ok'], isTrue);
    final lines = [
      for (final line in session.chat.values)
        if (line['at'] == 7000) line['text'],
    ];
    expect(lines, ['is a set fine?', 'What does a set cost here?']);
    expect(session.events().where((e) => e['event'] == 'grade'), isEmpty);
    final told = session.events().where((e) => e['via'] == 'phone-claude');
    expect(told.map((e) => e['event']), everyElement('chat'));
    expect(jsonEncode(told.toList()), isNot(contains('pass')));
    expect(steps(session), before);
    expect(session.notes, hasLength(1));
    expect(session.notes.single, contains('Claude on the phone'));
  });

  test('a hint, an opener and a line that is already here', () async {
    await send(1, _start);
    await result(1);
    final session = relay.coach.session!;
    final had = session.chat.length;
    for (final (n, extra) in <(int, Json)>[
      (2, {'kind': 'hint', 'by': 'local'}),
      (3, {'kind': 'opener'}),
      (4, {'said': true}),
    ]) {
      await send(n, _req('phone_turn', {..._turn, ...extra}));
      expect((await result(n))['ok'], isTrue);
    }
    // Two lines for the hint, one for each of the others.
    expect(session.chat.length, had + 4);
    expect(session.notes.first, contains('the small model on the phone'));
  });

  test('a bad turn, and one for another session, are refused', () async {
    await send(1, _start);
    await result(1);
    var n = 2;
    for (final bad in <Json>[
      {'kind': 'grade'},
      {'by': 'desktop'},
      {'at': 'now'},
      {'reply': ''},
    ]) {
      await send(n, _req('phone_turn', {..._turn, ...bad}));
      expect((await result(n++))['code'], 'bad_request');
    }
    final other = {..._turn, 'session': '20261023-170448-0000'};
    await send(n, _req('phone_turn', other));
    expect((await result(n))['code'], 'not_live');
  });
}
