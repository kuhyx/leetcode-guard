import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/guard/solve_steps.dart';
import 'package:leetcode_guard/guard/view_data.dart';
import 'package:leetcode_guard/guard/view_types.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/problem_list.dart';
import 'package:material_ui/material_ui.dart';

const _model = ViewModel(
  headline: '1',
  balanceLine: '',
  statusLine: '',
  notes: [],
  unlocked: false,
  showEscape: false,
  problems: [
    ProblemLine(
      label: '1. Two Sum',
      url: 'https://leetcode.com/problems/two-sum/',
      slug: 'two-sum',
      difficulty: 'Easy',
    ),
    ProblemLine(label: 'review', url: '/review'),
  ],
);

void main() {
  Future<List<String>> pump(WidgetTester tester, StepTicks? ticks) async {
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProblemRows(
            model: _model,
            theme: const LockTheme(1080),
            hooks: ViewHooks(onOpen: opened.add, ticks: ticks),
          ),
        ),
      ),
    );
    return opened;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('a row leads to its steps; ticks are kept in order', (
    tester,
  ) async {
    final ticks = MemoryStepTicks();
    final opened = await pump(tester, ticks);
    // The review row is no problem: no steps.
    expect(find.byIcon(Icons.checklist), findsOneWidget);
    await tap(tester, find.byIcon(Icons.checklist));
    expect(find.text('Restate it, one example'), findsOneWidget);
    expect(find.text('10'), findsWidgets);
    // Only the next one can be ticked.
    await tap(tester, find.byKey(const Key('step-2')));
    expect(ticks.of('two-sum'), 0);
    await tap(tester, find.byKey(const Key('step-0')));
    await tap(tester, find.byKey(const Key('step-1')));
    expect(ticks.of('two-sum'), 2);
    expect(find.byIcon(Icons.check_box), findsNWidgets(2));
    // The last tick can be taken back.
    await tap(tester, find.byKey(const Key('step-1')));
    expect(ticks.of('two-sum'), 1);
    await tap(tester, find.byIcon(Icons.open_in_new));
    expect(opened, ['https://leetcode.com/problems/two-sum/']);
    await tap(tester, find.byIcon(Icons.arrow_back));
    expect(find.text('1. Two Sum'), findsOneWidget);
    expect(find.byIcon(Icons.playlist_add_check), findsOneWidget);
    await tap(tester, find.byIcon(Icons.playlist_add_check));
    await tap(tester, find.byIcon(Icons.restart_alt));
    expect(ticks.of('two-sum'), 0);
  });

  testWidgets('what to do at 15 minutes is spoken, not painted', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, MemoryStepTicks());
    await tap(tester, find.byIcon(Icons.checklist));
    expect(find.bySemanticsLabel(RegExp('write down where')), findsWidgets);
    expect(find.textContaining('write down'), findsNothing);
    handle.dispose();
  });

  testWidgets('a surface without ticks shows no steps', (tester) async {
    await pump(tester, null);
    expect(find.byIcon(Icons.checklist), findsNothing);
  });
}
