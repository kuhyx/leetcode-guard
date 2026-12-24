// The one extra tab on the phone: the same sites as on the PC, no more.
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/ui/search_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../support/fake_webview.dart';
import '../support/text_scan.dart';

void main() {
  test('it shows the search and the sites of the list', () {
    for (final url in [
      '$kSearchStart',
      'https://html.duckduckgo.com/html/?q=heap',
      'https://duckduckgo.com/l/?uddg=https%3A%2F%2Fgo.dev',
      'https://stackoverflow.com/questions/1',
      'https://en.wikipedia.org/wiki/Heap',
      'https://docs.python.org/3/',
    ]) {
      expect(isSearchPage(url), isTrue, reason: url);
    }
  });

  test('it shows nothing else', () {
    for (final url in [
      'https://duckduckgo.com/?q=cats&iax=videos&ia=videos',
      'https://leetcode.com/problems/two-sum/solutions/',
      'https://www.youtube.com/',
      'https://evilstackoverflow.com/',
      'https://stackoverflow.com.evil.example/',
      'https://user@go.dev/',
      'https://go.dev:8443/',
      'http://go.dev/',
      'intent://go.dev#Intent;end',
      'https://[bad',
      '',
    ]) {
      expect(isSearchPage(url), isFalse, reason: url);
    }
  });

  testWidgets('its page and its frames keep to those sites', (tester) async {
    final web = installFakeWebView();
    openSearchTab();
    await tester.pump();
    expect(web.controller.loaded, [kSearchStart]);
    expect(web.controller.javaScript, JavaScriptMode.unrestricted);
    final d = web.delegate;
    expect(await d.decide('https://go.dev/'), NavigationDecision.navigate);
    for (final main in [true, false]) {
      expect(
        await d.decide('https://www.youtube.com/embed/x', mainFrame: main),
        NavigationDecision.prevent,
      );
    }
  });

  testWidgets('back walks its history, then goes back to the problem', (
    tester,
  ) async {
    final web = installFakeWebView();
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: key, home: const Scaffold()),
    );
    final tab = openSearchTab();
    key.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => SearchView(web: tab)),
    );
    await tester.pumpAndSettle();
    expectNoWords([find.byType(SearchView)], {}, where: 'search tab');
    web.controller.history = 1;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(web.controller.wentBack, 1);
    expect(find.byType(SearchView), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SearchView), findsNothing);
  });
}
