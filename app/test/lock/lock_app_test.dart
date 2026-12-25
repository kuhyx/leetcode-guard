import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/strip_text.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:leetcode_guard/guard/view_types.dart';
import 'package:leetcode_guard/lock/escape_form.dart';
import 'package:leetcode_guard/lock/lock_app.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/lock_window.dart';
import 'package:leetcode_guard/lock/padlock.dart';
import 'package:leetcode_guard/lock/problem_list.dart';
import 'package:leetcode_guard/lock/strip_dots.dart';
import 'package:leetcode_guard/lock/strip_view.dart';
import 'package:leetcode_guard/lock/x_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../guard/golden.dart';
import 'fake_screen.dart';
import 'window_bench.dart';

const Monitor _low = (
  name: 'LVDS',
  area: Rect.fromLTWH(0, 0, 800, 600),
  primary: true,
);

void main() {
  setUp(catchLog);
  final did = <String>[];
  setUp(did.clear);

  Future<LockWindow> open(
    WidgetTester tester, {
    List<Monitor> on = const [big],
    bool real = true,
  }) async {
    final bench = WindowBench(real: real)..screen.on = on;
    final all = on
        .map((one) => one.area)
        .reduce((a, b) => a.expandToInclude(b));
    tester.view
      ..physicalSize = all.size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await bench.window.resume();
    bench.window.hooks = WindowHooks(
      view: ViewHooks(
        onOpen: (url) => did.add('open $url'),
        onReveal: (rows) => did.add('reveal $rows'),
        onEscape: () => did.add('escape'),
        onRework: (slug) => did.add('rework $slug'),
        onLearn: (route) => did.add('learn $route'),
      ),
    );
    await tester.pumpWidget(LockApp(window: bench.window));
    return bench.window;
  }

  Future<void> show(WidgetTester tester, LockWindow window) async {
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  AppButtonTone? toneOf(WidgetTester tester, IconData icon) =>
      tester.widget<GlyphButton>(find.widgetWithIcon(GlyphButton, icon)).tone;

  testWidgets('the way out is there before anything else', (tester) async {
    await open(tester);
    expect(find.textContaining('Ctrl+Alt+F2 ⊘'), findsOne);
    expect(find.textContaining('leetcode-guard.service'), findsOne);
    expect(find.byType(Padlock), findsNothing);
    expect(find.byType(KuhyCredit), findsOne);
  });

  testWidgets('every monitor shows the lock at its own place', (tester) async {
    final window = await open(tester, on: [big, small]);
    window.paint(shown(notes: ['A', 'B']));
    await show(tester, window);
    expect(find.text('HEAD'), findsExactly(2));
    expect(find.text('A${Glyph.sep}B'), findsExactly(2));
    final right = tester.getCenter(find.text('HEAD').last);
    expect(small.area.contains(right), isTrue);
    await tester.tap(find.byIcon(Icons.open_in_new).last);
    expect(did, ['open url3']);
    // Its place is kept, but nothing is drawn there and nothing can be hit.
    expect(find.byIcon(Icons.question_mark).hitTestable(), findsNothing);
    window.paint(shown(unlocked: true));
    await show(tester, window);
    expect(tester.widget<Padlock>(find.byType(Padlock).first).open, isTrue);
  });

  testWidgets('a low monitor cuts nothing off', (tester) async {
    final window = await open(tester, on: [_low]);
    window
      ..paint(shown(problems: 30, showEscape: true, notes: ['A']))
      ..openForm(freshTracker(), did.add);
    await show(tester, window);
    for (final part in [
      find.textContaining('leetcode-guard.service'),
      find.widgetWithIcon(GlyphButton, Icons.logout),
      find.byType(EscapeForm),
    ]) {
      final box = tester.getRect(part);
      expect(_low.area.expandToInclude(box), _low.area);
    }
  });

  testWidgets('more rows come near the end of the list', (tester) async {
    final window = await open(tester);
    window.paint(shown(problems: 20));
    await show(tester, window);
    final tall = tester.getSize(find.byType(ProblemRows)).height;
    expect(tall, 8 * 56);
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(did, isEmpty);
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(did, ['reveal 20']);
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(did, ['reveal 20']);
    expect(find.text('P20'), findsOne);
    // Solved ones leave a gap, and an empty list says what to look for.
    window.paint(shown(problems: 0));
    await show(tester, window);
    expect(tester.getSize(find.byType(ProblemRows)).height, tall);
    expect(find.text('∗  ◆'), findsOne);
  });

  testWidgets('a unit to solve has its line and the chat', (tester) async {
    final window = await open(tester);
    window.paint(
      shown(
        screen: const PhaseScreen(
          phase: Phase.solve,
          unit: 'arrays',
          unitBar: 'arrays 1/3',
          rework: ('leetcode', 'arrays'),
        ),
      ),
    );
    await show(tester, window);
    expect(find.text('arrays 1/3'), findsOne);
    // The second row has no slug to talk about.
    expect(find.byIcon(Icons.question_mark).hitTestable(), findsExactly(2));
    await tester.tap(find.byIcon(Icons.question_mark).last);
    expect(did, ['rework slug3']);
  });

  testWidgets('the theory card opens the tutor', (tester) async {
    PhaseScreen theory(String button, {String mark = '', double? part}) =>
        PhaseScreen(
          phase: Phase.theory,
          unit: 'arrays',
          card: TheoryCard(
            title: '✎ arrays',
            readyMark: mark,
            counts: '1/2',
            rate: '25′ → ◆',
            button: button,
            fraction: part,
            route: '/learn/a/b',
          ),
        );
    final window = await open(tester);
    window.paint(shown(screen: theory(Glyph.learn, part: 0.5)));
    await show(tester, window);
    await tester.tap(find.byIcon(Icons.play_arrow));
    expect(did, ['learn /learn/a/b']);
    expect(toneOf(tester, Icons.play_arrow), isNull);
    window.paint(shown(screen: theory(Glyph.noEntry, mark: '◌')));
    await show(tester, window);
    expect(toneOf(tester, Icons.block), AppButtonTone.danger);
    expect(find.text('◌'), findsOne);
  });

  testWidgets('a failure is red on the status line', (tester) async {
    final window = await open(tester);
    Color? colour(String text) =>
        tester.widget<Text>(find.text(text)).style!.color;
    window.paint(shown());
    await show(tester, window);
    expect(colour('STATUS'), AppPalette.mutedOnDark);
    window.paint(shown(statusOk: false));
    await show(tester, window);
    expect(colour('STATUS'), AppPalette.danger);
    window.warn('⚠ url');
    await show(tester, window);
    expect(colour('⚠ url'), AppPalette.danger);
  });

  testWidgets('the form keeps what is typed and lets out', (tester) async {
    final window = await open(tester);
    window.paint(shown());
    await show(tester, window);
    expect(find.byIcon(Icons.logout), findsNothing);
    window.paint(shown(showEscape: true));
    await show(tester, window);
    await tester.tap(find.byIcon(Icons.logout));
    expect(did, ['escape']);
    final tracker = freshTracker();
    window.openForm(tracker, did.add);
    await show(tester, window);
    final submit = find.widgetWithIcon(GlyphButton, Icons.check);
    await tester.tap(submit);
    await show(tester, window);
    expect(find.text(Glyph.blind), findsOne);
    final fields = find.byType(TextField);
    bool red(int i) =>
        tester.widget<TextField>(fields.at(i)).decoration!.errorText != null;
    // The field that refused the form is the red one.
    expect([red(0), red(1), red(2)], [true, false, false]);
    await tester.enterText(fields.at(0), 'ill');
    await tester.enterText(fields.at(1), 'now');
    window.paint(shown(showEscape: true));
    await show(tester, window);
    expect(find.text('ill'), findsOne);
    await tester.enterText(fields.at(2), 'x' * 120);
    await show(tester, window);
    expect(find.text('120/120'), findsOne);
    await tester.tap(submit);
    await show(tester, window);
    expect(did, ['escape', 'ill']);
    expect(find.byType(EscapeForm), findsNothing);
    window.openForm(tracker, did.add);
    await show(tester, window);
    expect(find.textContaining('ill: xxx'), findsOne);
  });

  testWidgets('a demo can be closed, an evening ended', (tester) async {
    final window = await open(tester, real: false);
    expect(find.textContaining('Ctrl+Alt+F1'), findsOne);
    window.hooks = WindowHooks(
      onClose: () => did.add('close'),
      onEndEvening: () => did.add('end'),
      stop: 'stop evening',
    );
    await show(tester, window);
    await tester.tap(find.byIcon(Icons.close));
    await tester.tap(find.byIcon(Icons.nightlight));
    expect(did, ['close', 'end']);
    expect(find.textContaining('stop evening'), findsOne);
  });

  testWidgets('the strip fits its window exactly', (tester) async {
    final window = await open(tester);
    await window.suspend(held: true);
    window.hooks = WindowHooks(
      onBack: () => did.add('back'),
      onTab: () => did.add('tab'),
    );
    for (final text in const [
      StripText(needed: 3, earned: 1, extraTab: true, verifying: true),
      StripText(needed: 40, fastPathDown: true, extraTab: true),
      StripText(needed: 0, extraTab: true),
    ]) {
      window.strip(text);
      tester.view.physicalSize = Size(
        stripWidth.toDouble(),
        stripHeight(text, const LockTheme(2160)),
      );
      await show(tester, window);
      expect(find.text(Glyph.solved), text.paid ? findsOne : findsNothing);
      final bottom = tester.getRect(find.byIcon(Icons.undo)).bottom;
      expect(bottom, lessThan(tester.view.physicalSize.height));
    }
    await tester.tap(find.byIcon(Icons.undo));
    await tester.tap(find.byIcon(Icons.swap_horiz));
    expect(did, ['back', 'tab']);
  });

  test('drawn again only when something changed', () {
    const open = PadlockPainter(open: true);
    expect(open.shouldRepaint(const PadlockPainter(open: true)), isFalse);
    expect(open.shouldRepaint(const PadlockPainter(open: false)), isTrue);
    DotPainter dots(int filled, int hollow) =>
        DotPainter(dotGrid(filled, hollow, width: stripWidth));
    expect(dots(1, 1).shouldRepaint(dots(1, 1)), isFalse);
    expect(dots(1, 1).shouldRepaint(dots(1, 2)), isTrue);
    expect(dots(1, 1).shouldRepaint(dots(2, 0)), isTrue);
  });
}
