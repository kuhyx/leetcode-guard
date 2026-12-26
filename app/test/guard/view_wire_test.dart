import 'dart:convert';

import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:leetcode_guard/guard/view_rows.dart';
import 'package:leetcode_guard/guard/view_wire.dart';
import 'package:test/test.dart';

Object? _sent(ViewModel model) => jsonDecode(jsonEncode(viewToJson(model)));

void main() {
  const theory = ViewModel(
    headline: 'o',
    balanceLine: 'b',
    statusLine: 'not sent',
    notes: ['n'],
    unlocked: false,
    showEscape: true,
    problems: [
      ProblemLine(
        label: '1  A',
        url: 'u',
        slug: 'a',
        mark: 'm',
        difficulty: 'Easy',
      ),
    ],
    screen: PhaseScreen(
      phase: Phase.theory,
      unit: 'U',
      card: TheoryCard(
        title: 't',
        readyMark: '',
        counts: '1 / 2',
        rate: 'r',
        button: '>',
        fraction: 0.5,
        route: '/learn/s/m',
      ),
    ),
  );
  const solve = ViewModel(
    headline: 'o',
    balanceLine: 'b',
    statusLine: '',
    notes: [],
    unlocked: true,
    showEscape: false,
    problems: [],
    screen: PhaseScreen(phase: Phase.solve, rework: ('s', 'm')),
  );

  test('what arrives is what was sent', () {
    for (final model in [theory, solve]) {
      final back = viewFromJson(_sent(model))!;
      expect(viewToJson(back), viewToJson(model));
    }
  });

  test('the probe line and the way out stay on the PC', () {
    final back = viewFromJson(_sent(theory))!;
    expect(back.statusLine, '');
    expect(back.showEscape, isFalse);
  });

  test('anything else is no screen', () {
    expect(viewFromJson(null), isNull);
    expect(viewFromJson({'headline': 1}), isNull);
  });
}
