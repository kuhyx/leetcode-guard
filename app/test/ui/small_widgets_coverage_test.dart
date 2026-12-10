// Branches the flow tests never reach: an unknown difficulty, the last two
// refusal glyphs, the counter just under the limit, a run's error line.
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/coach/requests.dart';
import 'package:leetcode_guard/src/ui/card_pages.dart';
import 'package:leetcode_guard/src/ui/coach_dialogs.dart';
import 'package:leetcode_guard/src/ui/coach_glyphs.dart';
import 'package:leetcode_guard/src/ui/coach_run_result.dart';
import 'package:leetcode_guard/src/ui/coach_step_inputs.dart';
import 'package:leetcode_guard/src/ui/difficulty_mark.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    theme: buildDarkTheme(),
    home: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('an unknown difficulty is one muted diamond', (tester) async {
    await _pump(tester, const DifficultyMark(''));
    final icon = tester.widget<Icon>(find.byIcon(Icons.diamond));
    final context = tester.element(find.byType(DifficultyMark));
    expect(icon.color, Theme.of(context).colorScheme.onSurfaceVariant);
  });

  test('a session clash has its own glyph', () {
    expect(failureIcon('session_live'), Icons.play_disabled);
    expect(failureIcon('not_live'), Icons.stop_circle_outlined);
  });

  testWidgets('just under the limit the counter speaks plainly', (
    tester,
  ) async {
    await _pump(tester, const LimitCounter(7400, over: false));
    expect(
      find.bySemanticsLabel('7400 of $kMaxTextBytes bytes'),
      findsOneWidget,
    );
  });

  testWidgets("a run's error line is a red glyph that says it", (tester) async {
    await _pump(
      tester,
      const RunResults('example 1: got 2, expected 2\n\nboom'),
    );
    final icon = tester.widget<Icon>(find.byIcon(Icons.error_outline));
    expect(icon.semanticLabel, 'boom');
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('a section with no icon gets its number as a chip', (
    tester,
  ) async {
    await _pump(
      tester,
      const CardPages(cards: [Text('a'), Text('b')], header: [], footer: []),
    );
    expect(find.widgetWithText(ChoiceChip, '1'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '2'), findsOneWidget);
  });

  testWidgets('Escape answers the confirmation "no"', (tester) async {
    bool? answer;
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => answer = await confirmAction(
            context,
            action: Icons.visibility,
            semanticLabel: 'Reveal',
            confirmKey: const Key('yes'),
            cancelKey: const Key('no'),
          ),
          child: const Icon(Icons.add),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('yes')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('yes')), findsNothing);
    expect(answer, isFalse);
  });
}
