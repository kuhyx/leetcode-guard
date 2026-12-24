// The coach over an open problem: the Coach tab, with a way back.
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/coach/controller.dart';
import 'package:leetcode_guard/src/coach/ids.dart';
import 'package:leetcode_guard/src/state/controller.dart';
import 'package:leetcode_guard/src/ui/coach_page.dart';
import 'package:leetcode_guard/src/ui/coach_tab.dart';
import 'package:material_ui/material_ui.dart';

import '../support/coach_pump.dart';
import '../support/fake_coach_transport.dart';
import '../support/fakes.dart';
import '../support/fixtures.dart';

void main() {
  testWidgets('it shows the tab, opens its links, and closes', (tester) async {
    tester.view.physicalSize = kTallCoach;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clock = TestClock();
    final status = StatusController(
      source: FakeSource([fixtureText('snapshot_full')]),
      cache: MemoryCache(),
      clock: clockAfter(1),
    );
    addTearDown(status.dispose);
    await status.refresh();
    final coach = CoachController(
      transport: FakeCoachTransport(clock),
      devices: FixedDeviceId(),
      ulid: UlidGenerator(now: () => clock.ms),
      clock: clock.call,
    );
    addTearDown(coach.dispose);
    final opened = <Uri>[];
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        navigatorKey: key,
        home: const Scaffold(),
      ),
    );
    key.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => CoachPage(
          status: status,
          coach: coach,
          openUrl: (uri) async {
            opened.add(uri);
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CoachTab), findsOneWidget);
    await tester.tap(find.byKey(const Key('problem-missing-number')));
    await tester.pumpAndSettle();
    expect(opened, [
      Uri.parse('https://leetcode.com/problems/missing-number/'),
    ]);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(CoachPage), findsNothing);
  });
}
