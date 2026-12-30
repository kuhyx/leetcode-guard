import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/site/app.dart';
import 'package:leetcode_guard/site/log_solve.dart';
import 'package:leetcode_guard/site/rules.dart';
import 'package:leetcode_guard/site/sample.dart';
import 'package:leetcode_guard/site/snapshot.dart';
import 'package:leetcode_guard/site/store.dart';
import 'package:leetcode_guard/src/model/snapshot.dart';
import 'package:leetcode_guard/src/state/controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/text_scan.dart';

LoggedSolve _solve(String day, [String level = 'Easy']) =>
    LoggedSolve(day: day, title: 't', level: level, lang: 'go');

void main() {
  // 2026-12-21 is a Monday.
  final monday = DateTime.utc(2026, 12, 21);

  test('days cost 3, 2, 2, 2, 3, 4, 4 from Monday', () {
    expect(
      [for (var i = 0; i < 7; i++) dayCost(monday.add(Duration(days: i)))],
      [3, 2, 2, 2, 3, 4, 4],
    );
  });

  test('a missed day is debt; Monday then costs one more and repays it', () {
    final ledger = Ledger(start: '2026-12-20');
    expect(ledger.debt(monday).outstanding, 4);
    expect(ledger.cost(monday), 4);
    expect(ledger.settle(monday), isFalse);
    ledger.solves.add(_solve('2026-12-21', 'Hard'));
    expect(ledger.settle(monday), isTrue);
    expect(ledger.settle(monday), isFalse);
    expect(ledger.debt(monday).repaid, 1);
    // Tue-Thu carry no surcharge however much is owed.
    expect(ledger.cost(monday.add(const Duration(days: 1))), 2);
  });

  test('removing a solve of today takes the payment back', () {
    final ledger = Ledger(start: '2026-12-21');
    final hard = _solve('2026-12-21', 'Hard');
    ledger.solves.add(hard);
    ledger
      ..settle(monday)
      ..remove(hard, monday);
    expect(ledger.charges, isEmpty);
    expect(ledger.available, 0);
    final old = _solve('2026-12-20');
    ledger.solves.add(old);
    ledger.remove(old, monday);
    expect(ledger.solves, [old]);
  });

  test('projection matches the pay-it-all and by-the-rules readings', () {
    final p = projectionTo(Ledger(start: '2026-12-20'), monday, monday);
    expect(p['required'], 7);
    expect(p['rules_demand'], 4);
    expect(p['debt_left_by_rules'], 3);
  });

  test('targets ascend from today without repeats', () {
    final targets = projectionTargets(monday);
    expect(targets.first, monday);
    expect(targets.toSet().length, targets.length);
    expect(targets.last, DateTime.utc(2027, 11, 30));
  });

  test('streaks survive until a day is skipped', () {
    const days = ['2026-12-19', '2026-12-20'];
    expect(streaksOf(days, monday), (current: 2, longest: 2));
    final later = monday.add(const Duration(days: 1));
    expect(streaksOf(days, later), (current: 0, longest: 2));
    expect(streaksOf(const [], monday), (current: 0, longest: 0));
  });

  test('the sample month leaves today unpaid with debt, on any weekday', () {
    for (var i = 0; i < 7; i++) {
      final now = DateTime(2026, 12, 21 + i, 8);
      final ledger = sampleLedger(now);
      expect(ledger.charges.containsKey(dayKey(dayOf(now))), isFalse);
      expect(ledger.available, inInclusiveRange(0, 1));
      expect(ledger.debt(dayOf(now)).outstanding, greaterThan(0));
    }
  });

  test('the real model reads the snapshot', () {
    final now = DateTime(2026, 12, 22, 20);
    final body = jsonEncode(siteSnapshot(sampleLedger(now), now));
    final snap = Snapshot.tryParse(body)!;
    expect(snap.status!.locked, isTrue);
    expect(snap.status!.needed, greaterThan(0));
    expect(snap.profile!.calendar, isNotEmpty);
    expect(snap.projections!['2026-12-22']!.required, isNotNull);
  });

  test('the store saves, reloads and survives a damaged record', () async {
    SharedPreferences.setMockInitialValues({kLedgerKey: 'broken'});
    final prefs = await SharedPreferences.getInstance();
    DateTime clock() => DateTime(2026, 12, 22, 9);
    final store = SiteStore(prefs, clock: clock);
    expect(store.ledger.solves, isNotEmpty);
    await store.startEmpty();
    await store.log(title: 'Mine', level: 'Medium', lang: 'go');
    final again = SiteStore(prefs, clock: clock);
    expect(again.ledger.solves.single.title, 'Mine');
    expect(again.ledger.charges, {'2026-12-22': 2});
    await again.remove(again.ledger.solves.single);
    expect(again.ledger.charges, isEmpty);
    await again.loadSample();
    expect(await again.heartbeat(), isNotNull);
  });

  testWidgets('logging a solve pays the day and it can be removed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = SiteStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 12, 22, 9),
    );
    await store.startEmpty();
    final controller = StatusController(source: store, cache: const NoCache());
    await tester.pumpWidget(SiteGuardApp(store: store, controller: controller));
    await tester.pumpAndSettle();

    // The site keeps the app's textgate rule: no painted words.
    void noWords() => expect(
      wordsIn(paintedStrings([find.byType(MaterialApp)]), {
        'My solve',
        ...kLangs,
        // The navigation bar lays its hidden labels out at zero opacity.
        'Status',
        'Profile',
        'tooltip:',
      }).where((t) => !t.startsWith('tooltip:')),
      isEmpty,
    );
    noWords();

    await tester.tap(find.byKey(const Key('log-solve')));
    await tester.pumpAndSettle();
    noWords();
    await tester.enterText(find.byKey(const Key('solve-title')), 'My solve');
    await tester.tap(find.bySemanticsLabel('Medium'));
    await tester.tap(find.byKey(const Key('solve-save')));
    await tester.pumpAndSettle();
    expect(store.ledger.charges, {'2026-12-22': 2});

    await tester.tap(find.widgetWithIcon(ChoiceChip, Icons.edit_note));
    await tester.pumpAndSettle();
    expect(find.text('My solve'), findsOneWidget);
    noWords();
    await tester.tap(find.byTooltip('Remove My solve'));
    await tester.pumpAndSettle();
    expect(store.ledger.solves, isEmpty);

    await tester.tap(find.byTooltip('Data'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.auto_awesome));
    await tester.pumpAndSettle();
    // The question counts what it replaces, without words.
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('${store.ledger.solves.length}'),
      ),
      findsOneWidget,
    );
    noWords();
    await tester.tap(find.byTooltip('Replace'));
    await tester.pumpAndSettle();
    expect(store.ledger.solves, isNotEmpty);

    await tester.tap(find.byIcon(Icons.person));
    await tester.pumpAndSettle();
    // Every number is known: no '?' and no acceptance rate, which only
    // LeetCode knows.
    final easy = store.ledger.solves.where((s) => s.level == 'Easy').length;
    expect(find.text('$easy'), findsOneWidget);
    expect(find.text('?'), findsNothing);
    expect(find.byKey(const Key('section-acceptance-rate')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
