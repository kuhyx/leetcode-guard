/// A kept turn on the chat: the answer, who gave it, and that it waits.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/coach/controller.dart';
import 'package:leetcode_guard/src/coach/ids.dart';
import 'package:leetcode_guard/src/coach/local_store.dart';
import 'package:leetcode_guard/src/coach/phone/kept_turn.dart';
import 'package:leetcode_guard/src/coach/phone/phone_fallback.dart';
import 'package:leetcode_guard/src/coach/requests.dart';
import 'package:leetcode_guard/src/ui/coach_chat.dart';
import 'package:leetcode_guard/src/ui/coach_phone_turn.dart';
import 'package:leetcode_guard/src/ui/coach_session_banners.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_coach_transport.dart';

class _Slow implements PhoneFallback {
  Completer<PhoneReply> reply = Completer();

  @override
  Future<void> cancel(String id) async {}

  @override
  Future<bool> ready() async => true;

  @override
  Future<PhoneReply> answer(PhoneQuestion question) => reply.future;
}

void main() {
  testWidgets('the chat shows the phone asking, then its kept turn', (
    tester,
  ) async {
    final clock = TestClock();
    final transport = FakeCoachTransport(clock, phone: true);
    final phone = _Slow();
    final c = CoachController(
      transport: transport,
      devices: FixedDeviceId(),
      store: MemoryCoachStore(),
      phone: phone,
      ulid: UlidGenerator(now: () => clock.ms),
      clock: clock.call,
    );
    addTearDown(c.dispose);
    await tester.runAsync(() async {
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
      c.sendChat('why xor?');
      await pumpEventQueue();
    });
    final input = TextEditingController();
    addTearDown(input.dispose);
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: c,
            builder: (_, _) => Column(
              children: [
                SessionBanners(c),
                Expanded(
                  child: ChatPanel(
                    controller: c,
                    input: input,
                    onReveal: () async {},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await show();
    expect(find.byIcon(Icons.smartphone), findsWidgets);
    expect(find.bySemanticsLabel('The phone is answering...'), findsWidgets);
    await tester.runAsync(() async {
      phone.reply.complete((text: 'What is n?', by: 'claude'));
      await pumpEventQueue();
    });
    await tester.pump();
    expect(find.byType(PhoneTurnRow), findsOneWidget);
  });

  for (final refused in [false, true]) {
    testWidgets('refused: $refused', (tester) async {
      final controller = CoachController(
        transport: FakeCoachTransport(TestClock(), phone: true),
        devices: FixedDeviceId(),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PhoneTurnRow(
              KeptTurn(
                rid: '01JTEST0000000000000000000',
                session: 's',
                kind: 'chat',
                by: 'local',
                at: 0,
                reply: 'What is n?',
                text: 'why?',
                refused: refused,
              ),
              controller: controller,
            ),
          ),
        ),
      );
      expect(
        find.text('Answered by the small model on the phone: check it'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(refused ? kNotTaken : kWaitsForPc),
        findsOneWidget,
      );
    });
  }
}
