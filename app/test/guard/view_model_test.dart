import 'package:leetcode_guard/guard/balance.dart';
import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/guard/view_rows.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'view_fakes.dart';

PoolResolution _pool(Map<String, dynamic> row) {
  final theory = row['theory'];
  return PoolResolution(
    problems: [
      for (final problem in row['problems'] as List) Problem.parse(problem)!,
    ],
    source: PoolSource.cache,
    notes: const [],
    blocks: theory is List
        ? Blocks(
            const Curriculum([
              Unit(id: 'arrays', tags: {'array'}),
              Unit(id: 'stacks', tags: {'stack'}),
              Unit(id: 'graphs', tags: {'graph'}),
            ]),
            [for (final s in theory) Theory.values.byName(s as String)],
          )
        : null,
    delayed: [
      for (final pair in row['delayed'] as List)
        ((pair as List)[0] as String, (pair[1] as num).toDouble()),
    ],
  );
}

void main() {
  test('the whole lock is that of Python', () {
    catchLog();
    easyWarned.clear();
    addTearDown(easyWarned.clear);
    for (final row in golden('view_model').cast<Map<String, dynamic>>()) {
      final view = row['view'];
      final due = row['due'];
      final decision = GateDecision(
        state: GateState.values.firstWhere((s) => s.label == row['state']),
        day: Day.parse(row['day'] as String)!,
        cost: row['cost'] as int,
        needed: row['needed'] as int,
        balance: Balance(
          credits: row['available'] as int,
          charged: 0,
          discounted: row['discounted'] as int,
          solves: const {},
          integrityOk: row['integrity'] as bool,
        ),
        debt: Debt(
          owed: row['owed'] as int,
          repaid: row['repaid'] as int,
          missedDays: 1,
        ),
        reason: '',
      );
      final source = ViewSource(
        pool: _pool(row),
        auth: SignIn(
          '',
          cookies: row['signed_in'] as bool ? (session: 's', csrf: 'c') : null,
        ),
        limit: row['limit'] as int,
        solvedSlugs: {...(row['solved'] as List).cast<String>()},
        phase: view is Map<String, dynamic> ? FakeView(view) : null,
        review: due is String
            ? DueRead(
                DueStatus.values.byName(due),
                count: 4,
                target: ('algo', 'm2'),
              )
            : null,
      );
      final model = buildViewModel(
        decision,
        source,
        row['usable'] as bool
            ? const SolveProbe.known([], '')
            : const SolveProbe.unknown(''),
        checkedAt: DateTime.parse(row['at'] as String),
        showEscape: row['escape'] as bool,
      );
      expect({
        'headline': model.headline,
        'balance': model.balanceLine,
        'status': model.statusLine,
        'notes': model.notes,
        'problems': [for (final line in model.problems) lineRow(line)],
        'unlocked': model.unlocked,
        'escape': model.showEscape,
        'status_ok': model.statusOk,
        'needed': model.needed,
        'screen': screenRow(model.screen),
      }, row['model']);
    }
  });
}
