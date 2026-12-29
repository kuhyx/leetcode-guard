// The lock block: the PC lock's unit and rows, on top of the Status tab
// while today is unpaid.
import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/lock/phase_card.dart';
import 'package:leetcode_guard/src/ui/status_lock_block.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';
import '../support/pump.dart';
import '../support/text_scan.dart';

/// The solve fixture with its lock section replaced by [lock].
String _withLock(Object? lock) {
  final json = jsonDecode(fixtureText('snapshot_lock_solve')) as Map;
  (json['status'] as Map)['lock'] = lock;
  return jsonEncode(json);
}

/// The screen the PC sends, over [rows] and with [over] on top.
Map<String, Object?> _view(
  List<Map<String, Object?>> rows, [
  Map<String, Object?> over = const {},
]) => {
  'headline': '○',
  'balance_line': '◆ 0',
  'notes': <String>[],
  'unlocked': false,
  'phase': 'solve',
  'unit': 'Prefix sums',
  'unit_bar': '',
  'rework': null,
  'card': null,
  'problems': rows,
  ...over,
};

/// A lock still on its cards, its button going to [route].
String _theory(String route, {String button = '▶'}) => _withLock({
  'unpaid': true,
  'view': _view(
    [_problem(1)],
    {
      'phase': 'theory',
      'card': {
        'title': '✎  Prefix sums',
        'ready_mark': '',
        'counts': '76 / 84  ↻ 2',
        'fraction': 76 / 84,
        'rate': '12′ → 1◆',
        'button': button,
        'route': route,
      },
    },
  ),
});

Map<String, Object?> _problem(int i, {String? url}) => {
  'label': '$i  Problem $i',
  'url': url ?? 'https://leetcode.com/problems/problem-$i/',
  'slug': 'problem-$i',
  'mark': '◆',
  'difficulty': 'Medium',
};

void main() {
  // The kept ticks are read from here; without it no steps button appears.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a long title gets two whole lines on a phone', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const label = '1  Implement Stack using Queues';
    await pumpApp(
      tester,
      answers: [
        _withLock({
          'unpaid': true,
          'view': _view([
            {..._problem(1), 'label': label},
          ]),
        }),
      ],
    );
    final title = tester.renderObject<RenderParagraph>(find.text(label));
    expect(
      title.size.height,
      greaterThanOrEqualTo(title.getMaxIntrinsicHeight(title.size.width)),
    );
  });

  testWidgets('an unpaid SOLVE lock lists its problems in order', (
    tester,
  ) async {
    final opened = <Uri>[];
    await pumpApp(tester, answers: ['snapshot_lock_solve'], opened: opened);
    final block = find.byType(StatusLockBlock);
    expect(block, findsOneWidget);
    expect(
      find.descendant(of: block, matching: find.text('Prefix sums  2 / 9')),
      findsOneWidget,
    );
    final titles = [
      '1  Range Sum Query - Immutable',
      '2  Subarray Sum Equals K',
      '3  Count of Range Sum',
    ];
    final ys = [for (final t in titles) tester.getCenter(find.text(t)).dy];
    expect(ys, orderedEquals([...ys]..sort()));
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('lock-row-1')),
        matching: find.byIcon(Icons.open_in_new),
      ),
    );
    expect(opened, [
      Uri.parse('https://leetcode.com/problems/subarray-sum-equals-k/'),
    ]);
    // The phone keeps its own ticks: every problem row leads to its steps.
    expect(
      find.descendant(of: block, matching: find.byIcon(Icons.checklist)),
      findsNWidgets(titles.length),
    );
    // Solving has no play button, as on the PC: the rows are the way in.
    expect(find.byKey(kLockPlayKey), findsNothing);
    expectNoWords(
      [block],
      {'Prefix sums  2 / 9', 'tooltip:open', 'tooltip:rework', ...titles},
      where: 'lock block',
    );
  });

  testWidgets('a review row opens the tutor review', (tester) async {
    final opened = <Uri>[];
    await pumpApp(tester, answers: ['snapshot_lock_review'], opened: opened);
    expect(find.text('↻  3'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.open_in_new));
    expect(opened, [Uri.parse('kuhytutor://review/arrays/prefix-sums')]);
  });

  testWidgets('learning shows the PC card; play opens the tutor', (
    tester,
  ) async {
    final opened = <Uri>[];
    await pumpApp(
      tester,
      opened: opened,
      answers: [_theory('/learn/arrays/prefix-sums')],
    );
    expect(find.text('76 / 84  ↻ 2'), findsOneWidget);
    await tester.tap(find.byKey(kLockPlayKey));
    expect(opened, [Uri.parse('kuhytutor://learn/arrays/prefix-sums')]);
  });

  for (final (route, button, icon) in [
    ('/edit/arrays/prefix-sums', '⚑', Icons.flag),
    ('/plan/arrays', '☰', Icons.menu),
  ]) {
    testWidgets('the button to $route is the PC one', (tester) async {
      final opened = <Uri>[];
      await pumpApp(
        tester,
        opened: opened,
        answers: [_theory(route, button: button)],
      );
      expect(find.byIcon(icon), findsOneWidget);
      await tester.tap(find.byKey(kLockPlayKey));
      expect(opened, [Uri.parse('kuhytutor:/$route')]);
    });
  }

  testWidgets('the ? on a solved-unit row opens the rework chat', (
    tester,
  ) async {
    final opened = <Uri>[];
    await pumpApp(tester, answers: ['snapshot_lock_solve'], opened: opened);
    await tester.tap(find.byIcon(Icons.question_mark).first);
    expect(
      opened.single.toString(),
      'kuhytutor://rework/arrays/prefix-sums/range-sum-query-immutable',
    );
  });

  for (final (name, answer) in [
    ('paid today', _withLock({'unpaid': false, 'unit': 'Prefix sums'})),
    ('no lock section', fixtureText('snapshot_full')),
    ('a malformed lock', _withLock(['unpaid'])),
  ]) {
    testWidgets('$name: no block', (tester) async {
      await pumpApp(tester, answers: [answer]);
      expect(find.byType(StatusLockBlock), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a link no app takes marks its row, never a silent no-op', (
    tester,
  ) async {
    final opened = <Uri>[];
    await pumpApp(
      tester,
      answers: ['snapshot_lock_solve'],
      opened: opened,
      opens: false,
    );
    final row = find.byKey(const Key('lock-row-1'));
    Finder inRow(IconData icon) =>
        find.descendant(of: row, matching: find.byIcon(icon));
    expect(inRow(Icons.link_off), findsNothing);
    await tester.tap(inRow(Icons.open_in_new));
    await tester.pump();
    expect(opened, hasLength(1));
    expect(inRow(Icons.link_off), findsOneWidget);
    expect(inRow(Icons.open_in_new), findsNothing);
  });

  testWidgets('a button no app takes says so', (tester) async {
    await pumpApp(
      tester,
      answers: [_theory('/learn/arrays/prefix-sums')],
      opens: false,
    );
    await tester.tap(find.byKey(kLockPlayKey));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(kLockPlayKey),
        matching: find.byIcon(Icons.link_off),
      ),
      findsOneWidget,
    );
  });

  testWidgets('unsafe targets are not followed', (tester) async {
    final opened = <Uri>[];
    await pumpApp(
      tester,
      opened: opened,
      answers: [
        _withLock({
          'unpaid': true,
          'view': _view([
            _problem(0, url: 'javascript:x'),
            _problem(1, url: '//evil'),
          ]),
        }),
      ],
    );
    for (final button in find.byIcon(Icons.open_in_new).evaluate().toList()) {
      await tester.tap(find.byWidget(button.widget));
    }
    await tester.pump();
    expect(opened, isEmpty);
    expect(find.byIcon(Icons.link_off), findsNWidgets(2));
  });

  testWidgets('many rows at a large text scale never squeeze the tab', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final rows = [for (var i = 0; i < 8; i++) _problem(i)];
    await pumpApp(
      tester,
      answers: [
        _withLock({'unpaid': true, 'view': _view(rows)}),
      ],
    );
    expect(tester.takeException(), isNull);
    final block = tester.getSize(find.byType(StatusLockBlock));
    // The card itself is capped; its bottom margin sits outside the cap.
    expect(
      block.height,
      lessThanOrEqualTo(kPhone.height * kLockMaxHeightShare),
    );
    // The section below keeps room for its chips and content.
    expect(find.byType(ChoiceChip).first.hitTestable(), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('tab-content'))).height,
      greaterThan(kPhone.height * 0.15),
    );
  });
}
