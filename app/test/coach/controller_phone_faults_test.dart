/// Two beats at once, a kill before or during the phone's answer, a phone
/// that cannot answer, and a PC that fails on a kept turn.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/coach/controller.dart';
import 'package:leetcode_guard/src/coach/ids.dart';
import 'package:leetcode_guard/src/coach/local_store.dart';
import 'package:leetcode_guard/src/coach/phone/kept_turn.dart';
import 'package:leetcode_guard/src/coach/phone/phone_fallback.dart';
import 'package:leetcode_guard/src/coach/requests.dart';

import '../support/fake_coach_transport.dart';

class _Phone implements PhoneFallback {
  String? cannot;
  void Function()? onReady;
  final List<String> cancelled = [];

  @override
  Future<bool> ready() async {
    onReady?.call();
    if (cannot case final String why) throw PhoneFailed(why);
    return true;
  }

  @override
  Future<void> cancel(String id) async => cancelled.add(id);

  @override
  Future<PhoneReply> answer(PhoneQuestion question) async =>
      (text: 'What does n = 0 give?', by: 'claude');
}

KeptTurn _turn(String rid) => KeptTurn(
  rid: rid,
  session: 's',
  kind: 'chat',
  by: 'claude',
  at: 1,
  reply: 'r',
);

final String _first = '${'0' * 25}1';
final String _second = '${'0' * 25}2';

void main() {
  late TestClock clock;
  late FakeCoachTransport transport;
  late MemoryCoachStore disk;
  late _Phone phone;
  late CoachController c;

  setUp(() {
    clock = TestClock();
    transport = FakeCoachTransport(clock, phone: true);
    transport.relay.version = 2;
    disk = MemoryCoachStore();
    phone = _Phone();
    c = CoachController(
      transport: transport,
      devices: FixedDeviceId(),
      store: disk,
      phone: phone,
      ulid: UlidGenerator(now: () => clock.ms),
      clock: clock.call,
    );
  });

  tearDown(() => c.dispose());

  void done(String rid, {bool ok = true, String code = ''}) =>
      transport.relay.done[rid] = {
        'ok': ok,
        'code': code,
        'error': '',
        'retry': false,
      };

  test('two beats at once take each turn once and lose none', () async {
    await c.restore();
    c.phoneTurns.addAll([_turn(_first), _turn(_second)]);
    done(_first);
    await Future.wait([c.refresh(), c.refresh()]);
    expect([for (final t in c.phoneTurns) t.rid], [_second]);
  });

  test(
    'a fault of the PC keeps the turn, under a new rid, for later',
    () async {
      await c.restore();
      c.phoneTurns.add(_turn(_first));
      done(_first, ok: false, code: 'worker_error');
      await c.refresh();
      final kept = c.phoneTurns.single;
      expect(kept.refused, isFalse);
      expect(kept.rid, isNot(_first));
      await c.refresh();
      expect(transport.sent, isEmpty);
      clock.advance(kStallAfter);
      await c.refresh();
      expect(transport.sent.single.$1, kept.rid);
    },
  );

  test('a turn of a session that is over is refused for good', () async {
    await c.restore();
    c.phoneTurns.add(_turn(_first));
    done(_first, ok: false, code: 'not_live');
    await c.refresh();
    expect(c.phoneTurns.single.refused, isTrue);
  });

  Future<void> start() async {
    await c.refresh();
    c.startSession('missing-number');
    await pumpEventQueue();
    for (var i = 0; i < 8; i++) {
      clock.advance(const Duration(seconds: 1));
      await c.tick();
      await pumpEventQueue();
    }
    transport.relay.beatAge = 300000;
    await c.refresh();
  }

  test('a new line is on disk before the phone is asked', () async {
    await start();
    String? kept;
    phone.onReady = () => kept = disk.values[kOutboxKey];
    c.sendChat('why?');
    await pumpEventQueue();
    expect(kept, contains('why?'));
  });

  test('a phone that cannot answer says why under the request', () async {
    await start();
    phone.cannot = 'Log in in claude-phone.';
    c.sendChat('why?');
    await pumpEventQueue();
    expect(c.pending!.text, 'Log in in claude-phone.');
  });

  test('a run that a kill left behind is withdrawn on restore', () async {
    await disk.write(
      kOutboxKey,
      '{"rid":"$_first","kind":"chat","body":{},"sent_at":1,"asked":true}',
    );
    await c.restore();
    expect(phone.cancelled, [_first]);
  });
}
