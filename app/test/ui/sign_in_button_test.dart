import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/ui/problem_opener.dart';
import 'package:leetcode_guard/src/ui/sign_in_button.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_webview.dart';

void main() {
  testWidgets('shows sending, then failed, then saved', (tester) async {
    var answer = Completer<String?>();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(body: SignInButton(signIn: () => answer.future)),
      ),
    );
    await tester.tap(find.byKey(kSignInKey));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    answer.complete('The PC is offline');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.byTooltip('The PC is offline'), findsOneWidget);

    answer = Completer<String?>();
    await tester.tap(find.byKey(kSignInKey));
    answer.complete(null);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.cloud_done), findsOneWidget);
  });

  testWidgets('a problem opened by the app has the button', (tester) async {
    installFakeWebView();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        navigatorKey: navigator,
        home: const SizedBox(),
      ),
    );
    final opener = InAppProblemOpener(
      navigator: navigator,
      fallback: (_) async => false,
      signIn: () async => null,
    );
    await opener(Uri.parse('https://leetcode.com/problems/two-sum/'));
    await tester.pumpAndSettle();
    expect(find.byKey(kSignInKey), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
