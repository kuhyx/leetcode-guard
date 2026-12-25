import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/unit_rank.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

/// The words Python uses for the states.
final Map<String, Theory> _theory = {
  for (final one in Theory.values) one.name: one,
};

void main() {
  test('the easy problems of the current block lead as in Python', () {
    catchLog();
    var led = 0;
    for (final (index, row) in golden('unit_rank').indexed) {
      final answer = row as Map<String, dynamic>;
      final home = tempHome();
      (answer['files'] as Map<String, dynamic>).forEach(
        (name, text) => put('${home.home}/$name.json', text as String),
      );
      final problems = ProblemPool.load(
        '${home.home}/pool_cache.json',
        goldenKey,
      )!.problems;
      final key = focusKey(
        Blocks(Curriculum.load('${home.home}/curriculum.json')!, [
          for (final one in answer['theory'] as List<dynamic>) _theory[one]!,
        ]),
        problems,
        {...(answer['solved'] as List<dynamic>).cast<String>()},
        tutor: TutorFiles(home.home, goldenKey),
        phaseFile: PhaseFile('${home.home}/theory_phase.json', goldenKey),
      );
      final keys = [for (final one in problems) key(one)];
      // Python's key has no first number when no block is current.
      final python = [
        for (final one
            in (answer['keys'] as List<dynamic>).cast<List<dynamic>>())
          [if (one.length == 2) 0, ...one],
      ];
      expect(
        [
          for (final (lead, waits, block) in keys) [lead, waits, block],
        ],
        python,
        reason: 'case $index',
      );
      if (keys.any((one) => one.$1 == 1)) led++;
    }
    expect(led, greaterThan(8));
  });
}
