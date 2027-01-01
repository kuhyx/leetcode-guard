import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/guard/strip_text.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:leetcode_guard/lock/lock_app.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/lock_window.dart';
import 'package:leetcode_guard/site/app.dart';
import 'package:leetcode_guard/site/store.dart';
import 'package:leetcode_guard/src/state/controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lock/fake_screen.dart';
import 'lock/window_bench.dart';
import 'support/coach_pump.dart';
import 'support/coach_rig.dart';
import 'support/pump.dart';

Future<void> _tabs(
  WidgetTester tester, {
  List<IconData> others = const [kCoachTab, kProfileTab, kPostmortemTab],
}) async {
  // Status is already open (its selected icon differs), so it comes last.
  await expectWcagAaa(tester);
  for (final tab in [...others, kStatusTab]) {
    await openTab(tester, tab);
    await expectWcagAaa(tester);
  }
}

Future<LockWindow> _lock(WidgetTester tester) async {
  final bench = WindowBench();
  tester.view
    ..physicalSize = big.area.size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await bench.window.resume();
  await tester.pumpWidget(LockApp(window: bench.window));
  return bench.window;
}

void main() {
  testWidgets('every tab holds WCAG AAA', (tester) async {
    await pumpApp(tester);
    await _tabs(tester);
  });

  testWidgets('the tabs with no data hold WCAG AAA', (tester) async {
    await pumpApp(tester, answers: [Exception('offline')]);
    await _tabs(tester);
  });

  testWidgets('the website holds WCAG AAA', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = SiteStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 12, 22, 9),
    );
    final controller = StatusController(source: store, cache: const NoCache());
    await tester.pumpWidget(SiteGuardApp(store: store, controller: controller));
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
    for (final tab in [Icons.person, Icons.lock_clock]) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.byIcon(tab),
        ),
      );
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    }
    // The form a solve is logged in, and the demo of the lock.
    for (final opener in [
      find.byKey(const Key('log-solve')),
      find.byTooltip('Lock'),
    ]) {
      await tester.tap(opener);
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    // The data menu and the question before a ledger is replaced.
    await tester.tap(find.byTooltip('Data'));
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
    await tester.tap(find.byType(PopupMenuItem<String>).first);
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
  });

  for (final size in [kDesktopCoach, kPhoneSession]) {
    testWidgets('the coach session holds WCAG AAA at $size', (tester) async {
      final rig = await pumpCoach(tester, size: size);
      await startMissingNumber(tester, rig);
      await expectWcagAaa(tester);
      // The question before the answer is shown. A phone has two panes.
      final phone = size == kPhoneSession;
      if (phone) {
        await tapKey(tester, 'chat');
        await expectWcagAaa(tester);
      }
      await typeInto(tester, 'chat-input', 'reveal');
      await tapKey(tester, 'chat-send');
      await expectWcagAaa(tester);
      await tester.tap(find.byKey(const Key('cancel-reveal')));
      await tester.pumpAndSettle();
      if (phone) await tapKey(tester, 'steps');
      await passToStep4(tester, rig);
      await expectWcagAaa(tester);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the commands sheet of an empty coach holds WCAG AAA', (
    tester,
  ) async {
    await pumpApp(tester, size: kPhoneCoach, answers: ['snapshot_coach_empty']);
    await openCoach(tester);
    await expectWcagAaa(tester);
    await openSheet(tester, const Key('show-commands'));
    await expectWcagAaa(tester);
  });

  testWidgets('the Show all sheets of Status hold WCAG AAA', (tester) async {
    await pumpApp(tester, answers: ['snapshot_full'], size: kTallCoach);
    final keys = [
      for (final e
          in find
              .byWidgetPredicate((w) => '${w.key}'.contains('show-all-'))
              .evaluate())
        e.widget.key!,
    ];
    expect(keys, isNotEmpty);
    for (final key in keys) {
      await openSheet(tester, key);
      await expectWcagAaa(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the strip over a problem holds WCAG AAA', (tester) async {
    final window = await _lock(tester);
    await window.suspend(held: true);
    window.hooks = WindowHooks(onBack: () {}, onTab: () {});
    const text = StripText(needed: 3, earned: 1, extraTab: true);
    window.strip(text);
    tester.view.physicalSize = Size(
      stripWidth.toDouble(),
      stripHeight(text, const LockTheme(2160)),
    );
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
  });

  testWidgets('the lock and its way out hold WCAG AAA', (tester) async {
    final window = await _lock(tester);
    await expectWcagAaa(tester);
    window.paint(shown(showEscape: true, notes: ['A note']));
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
    window.openForm(freshTracker(), (_) {});
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
  });

  testWidgets('the screens of each phase hold WCAG AAA', (tester) async {
    final window = await _lock(tester);
    for (final screen in const [
      // A unit to be learnt first, the same with no tutor route, then one to
      // be solved, and one with cards due before its problems.
      PhaseScreen(
        phase: Phase.theory,
        unit: 'arrays',
        card: TheoryCard(
          title: '✎ arrays',
          readyMark: '',
          counts: '1/2',
          rate: '25′ → ◆',
          button: '▶',
          fraction: 0.5,
          route: '/learn/a/b',
        ),
      ),
      PhaseScreen(
        phase: Phase.theory,
        unit: 'arrays',
        card: TheoryCard(
          title: '✎ arrays',
          readyMark: '…',
          counts: '0/2',
          rate: '25′ → ◆',
          button: '▶',
        ),
      ),
      PhaseScreen(
        phase: Phase.solve,
        unit: 'arrays',
        unitBar: 'arrays 1/3',
        rework: ('leetcode', 'arrays'),
      ),
      PhaseScreen(
        phase: Phase.solve,
        unit: 'arrays',
        unitBar: 'arrays 1/3',
        review: ReviewRow('/review/a', 4),
      ),
    ]) {
      window.paint(shown(screen: screen));
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    }
  });
}
