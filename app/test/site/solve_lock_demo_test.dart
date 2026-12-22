import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/site/solve_lock_demo.dart';
import 'package:material_ui/material_ui.dart';

import '../support/text_scan.dart';

void main() {
  testWidgets('solves earn the price, unlock, and leave no words', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.lock),
            onPressed: () => showSolveLockDemo(context, price: 3),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.lock));
    await tester.pumpAndSettle();
    expect(
      wordsIn(paintedStrings([find.byType(MaterialApp)]), {
        'tooltip:',
      }).where((t) => !t.startsWith('tooltip:')),
      isEmpty,
    );
    await tester.tap(find.byKey(const Key('demo-Easy')));
    await tester.pump();
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.tap(find.byKey(const Key('demo-Medium')));
    await tester.pump();
    expect(find.byIcon(Icons.lock_open), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('demo-credits')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
