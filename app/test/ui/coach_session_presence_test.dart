import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/coach/transport.dart';
import 'package:leetcode_guard/src/coach/wrapper_transport.dart';
import 'package:material_ui/material_ui.dart';

import '../support/coach_labels.dart';
import '../support/coach_rig.dart';

const _down = CoachUnavailable(
  CoachOutage.relayDown,
  'coach service not running',
);

void main() {
  // Offline-first: the controls stay live while the PC is away; a request
  // waits in the outbox and goes out by itself (controller_offline_test).
  testWidgets('phone: a heartbeat older than 2 min is "PC offline" and '
      'keeps the session controls', (tester) async {
    final rig = await pumpCoach(tester, size: kPhoneSession, phone: true);
    await startMissingNumber(tester, rig);
    expect(byLabelContaining('PC offline'), findsNothing);
    expect(await enabled(tester, 'submit-1'), isFalse, reason: 'empty answer');
    await typeInto(tester, 'answer-1', 'O(1) space');
    expect(await enabled(tester, 'submit-1'), isTrue);

    rig.transport.relay.beatAge = const Duration(
      minutes: 2,
      seconds: 1,
    ).inMilliseconds;
    await wait(tester, rig, 5);
    expect(byLabelContaining('PC offline'), findsOneWidget);
    expect(await enabled(tester, 'submit-1'), isTrue);
    // The last state stays on screen.
    expect(find.byKey(const Key('answer-1')), findsOneWidget);

    rig.transport.relay.beatAge = 0;
    await wait(tester, rig, 5);
    expect(byLabelContaining('PC offline'), findsNothing);
    expect(await enabled(tester, 'submit-1'), isTrue);
  });

  testWidgets('phone: the Coach tab shows PC offline before any session', (
    tester,
  ) async {
    await pumpCoach(
      tester,
      size: kPhoneSession,
      phone: true,
      before: (t) =>
          t.relay.beatAge = const Duration(minutes: 5).inMilliseconds,
    );
    await openCoachTab(tester);
    expect(byLabelContaining('PC offline'), findsOneWidget);
    expect(await enabled(tester, 'start-missing-number'), isTrue);
  });

  testWidgets('desktop: relay down names the service; a start pressed '
      'meanwhile goes out by itself once it runs', (tester) async {
    final rig = await pumpCoach(tester, before: (t) => t.outage = _down);
    await openCoachTab(tester);
    expect(byLabel(kRelayDownText), findsOneWidget);
    expect(
      find.text('systemctl --user start leetcode-coach-relay'),
      findsOneWidget,
    );
    await tapKey(tester, 'start-missing-number');
    expect(rig.controller.pending, isNotNull);
    expect(rig.transport.relay.ran, isEmpty);

    rig.transport.outage = null;
    await wait(tester, rig, 30);
    await settle(tester, rig);
    expect(byLabel(kRelayDownText), findsNothing);
    expect(rig.controller.pending, isNull);
    expect(rig.transport.relay.ran.single.$1, 'session_start');
    expect(rig.controller.sid, isNotNull);
  });

  testWidgets('desktop: relay down mid-session keeps the session on screen', (
    tester,
  ) async {
    final rig = await pumpCoach(tester);
    await startMissingNumber(tester, rig);
    rig.transport.outage = _down;
    await wait(tester, rig, 5);
    expect(byLabel(kRelayDownText), findsOneWidget);
    expect(find.byKey(const Key('answer-1')), findsOneWidget);
  });

  testWidgets('no reply in 300 s: "send again" resends the same rid', (
    tester,
  ) async {
    final rig = await pumpCoach(tester);
    await startMissingNumber(tester, rig);
    rig.transport.silent = true;
    await typeInto(tester, 'answer-1', 'O(1) space');
    await tapKey(tester, 'submit-1');
    await wait(tester, rig, 299);
    expect(byLabelContaining('No reply from PC'), findsNothing);
    await wait(tester, rig, 2);
    expect(byLabelContaining('No reply from PC'), findsOneWidget);
    rig.transport.silent = false;
    await tapKey(tester, 'send-again');
    await settle(tester, rig);
    final sent = rig.transport.sent;
    expect(sent[sent.length - 1].$1, sent[sent.length - 2].$1);
    expect(byLabel('passed'), findsOneWidget);
    expect(
      rig.transport.relay.ran.where((r) => r.$1 == 'grade_step'),
      hasLength(1),
    );
  });

  // The gallery's failure: the Coach tab under the session screen rebuilt
  // for two columns while still 332 px wide, and its problem rows broke.
  testWidgets('widening the window during a session keeps the covered tab '
      'laid out', (tester) async {
    final rig = await pumpCoach(tester, size: kPhoneSession, phone: true);
    await startMissingNumber(tester, rig);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
