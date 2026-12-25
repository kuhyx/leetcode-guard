import 'package:leetcode_guard/guard/balance.dart';
import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/view_marks.dart';
import 'package:leetcode_guard/guard/view_rows.dart';
import 'package:test/test.dart';

import 'golden.dart';

Blocks? _blocks(Object? theory) {
  if (theory is! List) return null;
  return Blocks(
    const Curriculum([
      Unit(id: 'arrays', tags: {'array'}),
      Unit(id: 'stacks', tags: {'stack'}),
      Unit(id: 'graphs', tags: {'graph'}),
    ]),
    [for (final state in theory) Theory.values.byName(state as String)],
  );
}

PoolResolution _pool(Map<String, dynamic> row) => PoolResolution(
  problems: [
    for (final problem in row['problems'] as List) Problem.parse(problem)!,
  ],
  source: PoolSource.cache,
  notes: const [],
  blocks: _blocks(row['theory']),
  delayed: [
    for (final pair in row['delayed'] as List)
      ((pair as List)[0] as String, (pair[1] as num).toDouble()),
  ],
);

void main() {
  test('rows are cut and formatted as Python does', () {
    for (final row in golden('view_rows').cast<Map<String, dynamic>>()) {
      final pool = _pool(row);
      final own = unitProblems(
        pool,
        row['unit'] as String,
        easyOnly: row['easy_only'] as bool,
      );
      expect([for (final problem in own) problem.slug], row['own']);
      expect(identical(own, pool.problems), row['same']);
      final (:lines, :dropped) = formatLines(own, pool, row['limit'] as int, {
        ...(row['solved'] as List).cast<String>(),
      }, narrowed: row['narrowed'] as bool);
      expect([
        for (final line in lines)
          [
            line.label,
            line.url,
            line.slug,
            line.mark,
            line.difficulty,
            line.delayed,
          ],
      ], row['lines']);
      expect(dropped, row['dropped']);
    }
  });

  test('marks are those of Python', () {
    for (final row in golden('view_marks').cast<Map<String, dynamic>>()) {
      final Object? dropped = row['dropped'];
      if (dropped is List) {
        expect(acceptedPrefix(dropped.cast()), row['prefix']);
        continue;
      }
      final decision = GateDecision(
        state: GateState.insufficient,
        day: Day(2026, 12, 25),
        cost: 1,
        balance: Balance(
          credits: 0,
          charged: 0,
          discounted: row['refused'] as int,
          solves: const {},
          integrityOk: row['integrity'] as bool,
        ),
        debt: Debt.none,
        reason: '',
      );
      final source = ViewSource(
        pool: _pool(const {'problems': <Object>[], 'delayed': <Object>[]}),
        auth: SignIn(
          '',
          cookies: row['signed_in'] as bool ? (session: 's', csrf: 'c') : null,
        ),
        limit: 8,
      );
      expect(notesFor(decision, source), row['notes']);
    }
  });

  test('a unit without Easy rows is logged once until it has some', () {
    final log = catchLog();
    easyWarned.clear();
    addTearDown(easyWarned.clear);
    for (final row in golden('view_fallback').cast<Map<String, dynamic>>()) {
      log.clear();
      noteEasyFallback(row['unit'] as String, empty: row['empty'] as bool);
      expect(log, row['logged']);
    }
  });
}
