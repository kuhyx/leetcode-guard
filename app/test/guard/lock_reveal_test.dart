import 'dart:async';

import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_reveal.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/view_rows.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'lock_after.dart';
import 'lock_fakes.dart';

PoolResolution _pool(int count, List<dynamic> delayed) => PoolResolution(
  problems: [
    for (var i = 0; i < count; i++)
      Problem(slug: 'p$i', difficulty: 'Easy', acceptance: 50),
  ],
  source: PoolSource.cache,
  notes: const [],
  delayed: [for (final i in delayed) ('p$i', 1)],
);

Answer _answer({required bool solved}) => Answer(
  data: {
    'question': {'status': solved ? 'ac' : null},
  },
);

void main() {
  RunState run() => RunState(demo: true, started: Duration.zero);

  test('batches as in Python', () async {
    catchLog();
    for (final row in golden('session_reveal').cast<Map<String, dynamic>>()) {
      final asked = <String>[];
      final solved = row['solved'] as List<dynamic>;
      final deps = fakeDeps(
        pool: _pool(row['count'] as int, row['delayed'] as List<dynamic>),
        post: (query, variables) async {
          final slug = variables['titleSlug']! as String;
          asked.add(slug);
          if (slug == row['raises']) throw StateError('scripted');
          if (row['down'] as bool) return const Answer(transportError: 'down');
          return _answer(solved: solved.contains(slug));
        },
      );
      final paints = <int>[];
      final reveal = Reveal(
        deps,
        run(),
        rows: () => [
          // A row without a slug is not a problem of the pool.
          for (final slug in ['', for (final p in deps.pool.problems) p.slug])
            ProblemLine(label: '', url: '', slug: slug),
        ],
        onSolved: () => paints.add(deps.pool.problems.length),
      );
      final batches = <List<String>>[];
      for (final depth in row['depths'] as List<dynamic>) {
        reveal.show(depth as int);
        await pumpEvents();
        batches.add([...asked]);
        asked.clear();
      }
      expect(
        {
          'asked': batches,
          'paints': paints,
          'blind': reveal.blind,
          'left': [for (final problem in deps.pool.problems) problem.slug],
        },
        {
          for (final name in ['asked', 'paints', 'blind', 'left'])
            name: row[name],
        },
        reason: '$row',
      );
    }
  });

  test('one batch at a time, and none after the close', () async {
    final answers = <Completer<Answer>>[];
    final deps = fakeDeps(
      pool: _pool(40, const []),
      post: (query, variables) {
        answers.add(Completer());
        return answers.last.future;
      },
    );
    final state = run();
    final reveal =
        Reveal(
            deps,
            state,
            rows: () => [
              for (final problem in deps.pool.problems)
                ProblemLine(label: '', url: '', slug: problem.slug),
            ],
            onSolved: () => fail('the lock is closed'),
          )
          ..show(15)
          ..show(16);
    expect(answers, hasLength(1));
    state.closed = true;
    answers.single.complete(_answer(solved: true));
    await pumpEvents();
    reveal.show(40);
    expect(answers, hasLength(1));
    expect(deps.pool.problems, hasLength(40));
  });
}
