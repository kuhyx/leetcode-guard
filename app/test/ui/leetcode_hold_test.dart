// A problem open on the phone marks a new solve and never holds the phone.
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/hold/exercise_watch.dart';
import 'package:leetcode_guard/src/hold/solve_probe.dart';
import 'package:leetcode_guard/src/ui/leetcode_view.dart';
import 'package:leetcode_guard/src/ui/search_view.dart';
import 'package:leetcode_guard/src/ui/status_suggestions.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_webview.dart';
import '../support/text_scan.dart';

final Uri _problem = Uri.parse('https://leetcode.com/problems/two-sum/');
const _before = '[{"id":"1"}]';
const _solved = '[{"id":"2"},{"id":"1"}]';

void main() {
  late FakeWebController page;
  late UrlOpener openUrl;
  late List<Uri> others;

  /// The view over a host page, as the opener pushes it.
  Future<FakeWebViewPlatform> open(WidgetTester tester) async {
    final web = installFakeWebView();
    others = [];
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

  testWidgets('a new solve shows a check mark and stops the checks', (
    tester,
  ) async {
    final web = await open(tester);
    web.delegate.finished('$_problem');
    expect(page.scripts, [kSolveProbe]);
    await says(tester, _before);
    expect(find.byKey(kLeetcodeCloseKey), findsOneWidget);
    expectNoWords([find.byType(LeetcodeView)], {}, where: 'problem view');

    await tester.pump(kProbeEvery);
    expect(page.scripts, [kSolveProbe, kSolveProbe]);
    await says(tester, _solved);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await tester.pump(kProbeEvery * 2);
    expect(page.scripts, hasLength(2), reason: 'nothing left to check');
    await tester.tap(find.byKey(kLeetcodeCloseKey));
    await tester.pumpAndSettle();
    expect(find.byType(LeetcodeView), findsNothing);
  });

  testWidgets('back walks the page history, then always leaves', (
    tester,
  ) async {
    await open(tester);
    await says(tester, _before);
    page.history = 1;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(page.wentBack, 1);
    page.history = 0;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(LeetcodeView), findsNothing);
  });

  testWidgets('out of sight, it does not check', (tester) async {
    await open(tester);
    await says(tester, _before);
    const away = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    away.forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump(kProbeEvery * 3);
    expect(page.scripts, isEmpty);
    const back = [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ];
    back.forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump(kProbeEvery);
    expect(page.scripts, [kSolveProbe]);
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
  });

  testWidgets('without a coach there is no button for it, and no opener', (
    tester,
  ) async {
    installFakeWebView();
    await tester.pumpWidget(MaterialApp(home: LeetcodeView(url: _problem)));
    expect(find.byKey(kLeetcodeCoachKey), findsNothing);
  });
}
