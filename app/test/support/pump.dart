import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/state/controller.dart';
import 'package:leetcode_guard/src/ui/app.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'fixtures.dart';

/// Phone portrait, the primary platform.
const kPhone = Size(390, 844);

/// A wide desktop window.
const kDesktop = Size(1400, 900);

/// Pumps the app over [answers] (fixture names are read as bodies).
Future<StatusController> pumpApp(
  WidgetTester tester, {
  List<Object?> answers = const ['snapshot_full'],
  Size size = kPhone,
  double devicePixelRatio = 1,
  FakeViewPadding padding = FakeViewPadding.zero,
  int minutes = 1,
  List<Uri>? opened,
  bool opens = true,
  WidgetBuilder? settingsBuilder,
  Widget? lockAction,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = devicePixelRatio;
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  addTearDown(tester.view.reset);
  final controller = StatusController(
    source: FakeSource([
      for (final a in answers)
        if (a is String && a.startsWith('snapshot_')) fixtureText(a) else a,
    ]),
    cache: MemoryCache(),
    clock: clockAfter(minutes),
  );
  await tester.pumpWidget(
    LeetGuardApp(
      controller: controller,
      openUrl: (uri) async {
        opened?.add(uri);
        return opens;
      },
      settingsBuilder: settingsBuilder,
      lockAction: lockAction,
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

/// The tab icons, as the bottom or top bar paints them unselected.
const IconData kStatusTab = Icons.shield_outlined;
const IconData kCoachTab = Icons.school_outlined;
const IconData kProfileTab = Icons.person_outline;
const IconData kPostmortemTab = Icons.fact_check_outlined;

/// Switches to the tab whose navigation icon is [icon] (the tab names are
/// spoken only, so tests tap the icon).
Future<void> openTab(WidgetTester tester, IconData icon) async {
  final nav = find.byWidgetPredicate(
    (w) => w is NavigationBar || w is AppPlaces,
  );
  await tester.tap(find.descendant(of: nav, matching: find.byIcon(icon)));
  await tester.pumpAndSettle();
}

/// Scrolls the visible list until [finder] is on screen.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}
