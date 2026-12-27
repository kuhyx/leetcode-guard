/// One request runs on one side only, and a turn the phone answered reaches
/// the PC once.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/coach/controller.dart';
import 'package:leetcode_guard/src/coach/ids.dart';
import 'package:leetcode_guard/src/coach/local_store.dart';
import 'package:leetcode_guard/src/coach/pending.dart';
import 'package:leetcode_guard/src/coach/phone/kept_turn.dart';
import 'package:leetcode_guard/src/coach/phone/phone_fallback.dart';
import 'package:leetcode_guard/src/coach/requests.dart';
import 'package:leetcode_guard/src/coach/transport.dart';

import '../support/fake_coach_transport.dart';

class _Phone implements PhoneFallback {
  bool there = true;
  String? fails;
  String? cannot;
  final List<String> cancelled = [];
  final List<PhoneQuestion> asked = [];

  @override
  Future<bool> ready() async {
    if (cannot case final String why) throw PhoneFailed(why);
    return there;
  }

  @override
  Future<void> cancel(String id) async => cancelled.add(id);

  @override
  Future<PhoneReply> answer(PhoneQuestion question) async {
    asked.add(question);
    if (fails case final String why) throw PhoneFailed(why);
    return (text: 'What does n = 0 give?', by: 'claude');
  }
}

const _away = 300000;

void main() {
  late TestClock clock;
  late FakeCoachTransport transport;
  late MemoryCoachStore disk;
  late _Phone phone;
  late CoachController c;

  CoachController make() => CoachController(
    transport: transport,
    devices: FixedDeviceId(),
    store: disk,
    phone: phone,
    ulid: UlidGenerator(now: () => clock.ms),
    clock: clock.call,
  );

  Future<void> run(int seconds) async {
    for (var i = 0; i < seconds; i++) {
      clock.advance(const Duration(seconds: 1));
      await c.tick();
      await pumpEventQueue();
    }
  }

  Future<void> start() async {
    await c.refresh();
    c.startSession('missing-number');
    await pumpEventQueue();
    await run(8);
    expect(c.sid, isNotNull);
  }

  Future<void> pcLeaves() async {
    transport.relay.beatAge = _away;
    await c.refresh();
    expect(c.presence, CoachPresence.pcOffline);
  }

  Future<void> pcReturns() async {
    transport.relay.beatAge = 0;
    transport.outage = null;
    await run(12);
  }

  List<String> kinds() => [for (final (kind, _) in transport.relay.ran) kind];

  Iterable<Object?> sentKinds() => transport.sent.map((s) => s.$2['kind']);

  setUp(() {
    clock = TestClock();
    transport = FakeCoachTransport(clock, phone: true);
    transport.relay.version = 2;
    disk = MemoryCoachStore();
    phone = _Phone();
    c = make();
  });

  tearDown(() => c.dispose());

  test(
    'with the PC there, the PC answers and the phone is not asked',
    () async {
      await start();
      expect(c.sendChat('why xor?'), isTrue);
      await pumpEventQueue();
      await run(8);
      expect(phone.asked, isEmpty);
      expect(kinds(), ['session_start', 'chat']);
    },
  );

  test('PC away: the phone answers, nothing is queued, and the PC hears of '
      'the turn once, under the same rid', () async {
    await start();
    await pcLeaves();
    expect(c.sendChat('why xor?'), isTrue);
    await pumpEventQueue();
    expect(c.pending, isNull);
    final turn = c.phoneTurns.single;
    expect(sentKinds(), isNot(contains('chat')));
    expect(disk.values[kTurnsKey], contains(turn.rid));

    await pcReturns();
    await run(30);
    expect(c.phoneTurns, isEmpty);
    expect(kinds(), ['session_start', 'phone_turn']);
    expect(transport.sent.where((s) => s.$1 == turn.rid), hasLength(1));
    expect(c.messages.map((m) => m.text), contains('What does n = 0 give?'));
  });

  test('a queued request is taken back before the phone answers it', () async {
    await start();
    transport.silent = true;
    c.hint();
    await pumpEventQueue();
    final rid = c.pending!.rid;
    await pcLeaves();
    await pumpEventQueue();
    expect(transport.withdrawn, [rid]);
    expect(c.phoneTurns.single.rid, rid);
    expect(c.pending, isNull);
  });

  test('the PC has it, or does not claim: the phone is not asked', () async {
    await start();
    transport
      ..silent = true
      ..withdraws = false;
    c.hint();
    await pumpEventQueue();
    await pcLeaves();
    await run(40);
    expect(phone.asked, isEmpty);
    expect(c.pending, isNotNull);

    transport.withdraws = true;
    transport.relay.version = 1;
    await run(40);
    expect(phone.asked, isEmpty);
  });

  test('the phone fails: the request goes to the PC with the reason shown, '
      'and the phone is not asked again', () async {
    await start();
    await pcLeaves();
    phone.fails = 'No quota. It waits for the PC.';
    transport.silent = true;
    c.sendChat('why xor?');
    await pumpEventQueue();
    await run(40);
    expect(phone.asked, hasLength(1));
    expect(c.pending!.text, 'No quota. It waits for the PC.');
    expect(sentKinds().where((k) => k == 'chat'), hasLength(1));
  });

  test(
    'no phone coach there, a grade or a reveal: all wait for the PC',
    () async {
      await start();
      await pcLeaves();
      phone.there = false;
      c.hint();
      await pumpEventQueue();
      expect(phone.asked, isEmpty);
      expect(c.pending!.phase, isNot(RequestPhase.phone));
      await pcReturns();
      await pcLeaves();
      phone.there = true;
      transport.silent = true;
      expect(c.gradeText(1, 'O(1) space'), isTrue);
      await run(10);
      expect(phone.asked, isEmpty);
      expect(c.phoneTurns, isEmpty);
      expect(c.gradeData(1), isNull);
    },
  );

  test('the PC has neither Claude nor a model: the phone answers, and the '
      'PC does not log the line twice', () async {
    await start();
    transport.relay.claudeOutUntil = clock.ms;
    c.sendChat('why xor?');
    await pumpEventQueue();
    await run(4);
    expect(c.phoneTurns.single.said, isTrue);
    expect(c.failure, isNull);
  });

  test(
    'offline with no database: kept over a restart, handed over later',
    () async {
      await start();
      transport.outage = const CoachUnavailable(
        CoachOutage.network,
        'no network',
        neverSent: true,
      );
      await c.refresh();
      c.sendChat('why xor?');
      await pumpEventQueue();
      final rid = c.phoneTurns.single.rid;
      c.dispose();
      c = make();
      await c.restore();
      expect(c.phoneTurns.single.rid, rid);
      expect(c.pending, isNull);
      await pcReturns();
      expect(c.phoneTurns, isEmpty);
      expect(kinds(), ['session_start', 'phone_turn']);
    },
  );

  /// A turn the phone answered, then the PC back, up to the first hand-over.
  Future<String> keptTurn() async {
    await start();
    await pcLeaves();
    c.sendChat('why xor?');
    await pumpEventQueue();
    return c.phoneTurns.single.rid;
  }

  test('a second question carries what the phone already said', () async {
    await keptTurn();
    await run(31);
    c.sendChat('and n = 1?');
    await pumpEventQueue();
    final lines = [for (final l in phone.asked.last.lines) l.text];
    expect(lines, containsAllInOrder(['why xor?', 'What does n = 0 give?']));
  });

  test(
    'taking back meets an outage: nothing is asked, it tries again',
    () async {
      await start();
      transport
        ..silent = true
        ..withdrawFails = const CoachUnavailable(CoachOutage.network, 'gone');
      c.hint();
      await pumpEventQueue();
      transport.relay.beatAge = _away;
      await c.refresh();
      await pumpEventQueue();
      expect(c.presence, CoachPresence.unreachable);
      expect(phone.asked, isEmpty);
      transport.withdrawFails = null;
      await run(40);
      expect(phone.asked, hasLength(1));
    },
  );

  test('the PC cannot and the phone fails: the PC failure is shown', () async {
    await start();
    phone.fails = 'No quota.';
    transport.relay.claudeOutUntil = clock.ms;
    c.sendChat('why xor?');
    await pumpEventQueue();
    await run(4);
    expect(c.pending, isNull);
    expect(c.failure, isNotNull);
    expect(c.phoneTurns, isEmpty);
  });

  test('rate limited: the turn goes again under a new rid', () async {
    final rid = await keptTurn();
    transport.relay.rateLimitNext = true;
    await pcReturns();
    await run(30);
    expect(c.phoneTurns, isEmpty);
    final turns = [
      for (final (id, req) in transport.sent)
        if (req['kind'] == 'phone_turn') id,
    ];
    expect(turns.first, rid);
    expect(turns.last, isNot(rid));
  });

  test('a refused turn stays, is shown so, and is not sent again', () async {
    await keptTurn();
    transport.submitFails = const CoachUnavailable(CoachOutage.rejected, 'no');
    await pcReturns();
    expect(c.phoneTurns.single.refused, isTrue);
    transport.submitFails = null;
    await run(30);
    c.dispose();
    c = make();
    await c.restore();
    expect(c.phoneTurns.single.refused, isTrue);
    expect(sentKinds(), isNot(contains('phone_turn')));
  });

  test('no result yet, or the PC has it: the turn waits', () async {
    await keptTurn();
    transport
      ..silent = true
      ..withdraws = false;
    await pcReturns();
    expect(sentKinds(), isNot(contains('phone_turn')));
    transport.withdraws = true;
    await run(12);
    expect(sentKinds().where((k) => k == 'phone_turn'), hasLength(1));
    transport.submitFails = const CoachUnavailable(CoachOutage.network, 'gone');
    await run(400);
    expect(c.phoneTurns, hasLength(1));
  });

  test('a store that is not JSON holds no turns', () {
    expect(decodeTurns('{'), isEmpty);
  });
}
