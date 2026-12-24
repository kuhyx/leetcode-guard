// The phone stays on a problem until a new solve lands (ask 22d1ea).
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/hold/exercise_watch.dart';
import 'package:leetcode_guard/src/hold/solve_probe.dart';
import 'package:leetcode_guard/src/ui/leetcode_view.dart';
import 'package:leetcode_guard/src/ui/let_go_button.dart';
import 'package:leetcode_guard/src/ui/search_view.dart';
import 'package:leetcode_guard/src/ui/status_suggestions.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_screen_hold.dart';
import '../support/fake_webview.dart';
import '../support/text_scan.dart';

final Uri _problem = Uri.parse('https://leetcode.com/problems/two-sum/');
const _before = '[{"id":"1"}]';
const _solved = '[{"id":"2"},{"id":"1"}]';

void main() {
  late FakeScreenHold phone;
  late FakeWebController page;
  late UrlOpener openUrl;
  late List<Uri> others;

  /// The view over a host page, as the opener pushes it.
  Future<FakeWebViewPlatform> open(WidgetTester tester) async {
    final web = installFakeWebView();
    others = [];
    phone = FakeScreenHold();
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
        builder: (_) => LeetcodeView(
          url: _problem,
          hold: phone,
          coach: (opener) {
            openUrl = opener;
            return const Scaffold(key: Key('coach'));
          },
          openOther: (uri) async {
            others.add(uri);
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    page = web.controller;
    web.delegate.progress(100);
    return web;
  }

  Future<void> says(WidgetTester tester, String message) async {
    page.post(message);
    await tester.pumpAndSettle();
  }

  testWidgets('it holds after the first reply and lets go on a solve', (
    tester,
  ) async {
    final web = await open(tester);
    web.delegate.finished('$_problem');
    expect(page.scripts, [kSolveProbe]);
    expect(find.byKey(kLeetcodeCloseKey), findsOneWidget);
    await says(tester, _before);
    expect(phone.on, isTrue);
    expect(find.byKey(kLeetcodeCloseKey), findsNothing);
    expect(find.byKey(kLetGoKey), findsOneWidget);
    expectNoWords([find.byType(LeetcodeView)], {}, where: 'held view');

    await tester.pump(kProbeEvery);
    expect(page.scripts, [kSolveProbe, kSolveProbe]);
    await says(tester, _solved);
    expect(phone.on, isFalse);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byKey(kLetGoKey), findsNothing);
    await tester.pump(kProbeEvery * 2);
    expect(page.scripts, hasLength(2), reason: 'nothing left to check');
    await tester.tap(find.byKey(kLeetcodeCloseKey));
    await tester.pumpAndSettle();
    expect(find.byType(LeetcodeView), findsNothing);
  });

  testWidgets('back never leaves a held page, only walks its history', (
    tester,
  ) async {
    await open(tester);
    await says(tester, _before);
    page.history = 1;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(page.wentBack, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(LeetcodeView), findsOneWidget);
    expect(phone.on, isTrue);
  });

  testWidgets('a 30 s press gives the phone back; a shorter one does not', (
    tester,
  ) async {
    await open(tester);
    await says(tester, _before);
    final lock = find.byKey(kLetGoKey);
    final short = await tester.startGesture(tester.getCenter(lock));
    await tester.pump();
    await tester.pump(kLetGoPress - const Duration(seconds: 1));
    final ring = find.byType(CircularProgressIndicator);
    expect(
      tester.widget<CircularProgressIndicator>(ring).value,
      closeTo(29 / 30, 0.01),
    );
    await short.up();
    await tester.pump(const Duration(seconds: 5));
    expect(tester.widget<CircularProgressIndicator>(ring).value, 0);
    final cut = await tester.startGesture(tester.getCenter(lock));
    await tester.pump();
    await tester.pump(const Duration(seconds: 9));
    await cut.cancel();
    await tester.pump(kLetGoPress);
    expect(phone.on, isTrue);

    final full = await tester.startGesture(tester.getCenter(lock));
    await tester.pump();
    // The ring is full only past the last moment.
    await tester.pump(kLetGoPress + const Duration(milliseconds: 1));
    await tester.pump();
    expect(phone.on, isFalse);
    expect(lock, findsNothing);
    await full.up();
    await tester.tap(find.byKey(kLeetcodeCloseKey));
    await tester.pumpAndSettle();
    expect(find.byType(LeetcodeView), findsNothing);
  });

  testWidgets('a phone without animations does not cut the 30 s short', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(tester);
    await says(tester, _before);
    final press = await tester.startGesture(
      tester.getCenter(find.byKey(kLetGoKey)),
    );
    await tester.pump();
    await tester.pump(kLetGoPress - const Duration(seconds: 1));
    await tester.pump();
    expect(phone.on, isTrue);
    await press.up();
  });

  testWidgets('a phone that can not be held says so and lets him out', (
    tester,
  ) async {
    await open(tester);
    phone.allowed = false;
    await says(tester, _before);
    expect(find.byIcon(Icons.lock_open), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(LeetcodeView), findsNothing);
  });

  testWidgets('out of sight, it does not check: no reply is not silence', (
    tester,
  ) async {
    await open(tester);
    await says(tester, _before);
    const away = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    away.forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump(kProbeEvery * (kMaxSilent + 5));
    expect(page.scripts, isEmpty);
    expect(phone.on, isTrue);
    const back = [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ];
    back.forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump(kProbeEvery);
    expect(page.scripts, [kSolveProbe]);
  });

  testWidgets('no replies for too long give the phone back', (tester) async {
    await open(tester);
    await says(tester, _before);
    for (var i = 0; i <= kMaxSilent; i++) {
      await tester.pump(kProbeEvery);
    }
    await tester.pump();
    expect(phone.on, isFalse);
    expect(find.byKey(kLeetcodeCloseKey), findsOneWidget);
  });

  testWidgets('the search opens over the problem and keeps its page', (
    tester,
  ) async {
    final web = await open(tester);
    await says(tester, _before);
    await tester.tap(find.byKey(kLeetcodeSearchKey));
    await tester.pumpAndSettle();
    final search = web.controller;
    expect(search, isNot(same(page)));
    expect(search.loaded, [kSearchStart]);
    await tester.tap(find.byKey(kSearchCloseKey));
    await tester.pumpAndSettle();
    expect(phone.on, isTrue);
    await tester.tap(find.byKey(kLeetcodeSearchKey));
    await tester.pumpAndSettle();
    expect(web.controller, same(search), reason: 'one tab, not a new one');
  });

  testWidgets('the coach opens over the problem; its links stay in here', (
    tester,
  ) async {
    await open(tester);
    await says(tester, _before);
    await tester.tap(find.byKey(kLeetcodeCoachKey));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach')), findsOneWidget);
    final tutor = Uri.parse('kuhytutor://review/s/m');
    expect(await openUrl(tutor), isTrue);
    expect(others, [tutor]);

    final next = Uri.parse('https://leetcode.com/problems/add-two-numbers/');
    expect(await openUrl(next), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach')), findsNothing);
    expect(page.loaded, [_problem, next]);
    expect(phone.on, isTrue);
  });

  testWidgets('without a coach there is no button for it, and no opener', (
    tester,
  ) async {
    installFakeWebView();
    await tester.pumpWidget(MaterialApp(home: LeetcodeView(url: _problem)));
    expect(find.byKey(kLeetcodeCoachKey), findsNothing);
  });
}
