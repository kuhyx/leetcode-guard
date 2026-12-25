import 'dart:convert';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/web_theory.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

String pathOf(GuardFiles home, String name) => switch (name) {
  'guard_ledger' => home.ledger,
  'difficulty' => home.difficulty,
  'pool_cache' => home.pool,
  'theory_phase' => home.phase,
  'unit_finish' => home.unitFinish,
  'curriculum' => '${home.home}/curriculum.json',
  _ => '${home.tutor}/$name.json',
};

class _Unreadable extends GuardFiles {
  const new(super.home);

  @override
  String get ledger => throw StateError('no ledger');
}

void main() {
  test('answers as Python does', () {
    catchLog();
    final cases = golden('web_theory').cast<Map<String, dynamic>>();
    for (final (index, row) in cases.indexed) {
      final home = tempHome();
      (row['files'] as Map<String, dynamic>).forEach(
        (name, text) => put(pathOf(home, name), text as String),
      );
      final answer = theoryPayload(
        files: home,
        key: goldenKey,
        curriculum: Curriculum.load(pathOf(home, 'curriculum')),
        now: DateTime.parse('2026-12-24T12:30:01.000250+01:00'),
      );
      expect(answer, jsonDecode(row['answer'] as String), reason: '$index');
      expect(
        (answer['theory']! as Map).keys,
        ((jsonDecode(row['answer'] as String) as Map)['theory'] as Map).keys,
      );
    }
  });

  test('a failure inside answers null and logs', () {
    final log = catchLog();
    final answer = theoryPayload(
      files: const _Unreadable('/nowhere'),
      key: goldenKey,
      curriculum: null,
      now: goldenNow,
    );
    expect(answer['theory'], {
      'checked': false,
      'day': '2026-12-24',
      'unit': null,
      'phase': null,
      'minutes_today': null,
      'minutes_into_credit': null,
      'minutes_per_credit': 12,
      'credits_today': null,
      'needed': null,
    });
    expect(log.single, contains('theory route failed'));
  });
}
