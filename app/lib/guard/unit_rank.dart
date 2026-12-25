/// The order of the suggestions: the easy problems of the current block first
/// (`_unit_rank.py`).
///
/// The phase is the one the lock's header shows, so the two never disagree.
library;

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

/// What the suggestions are sorted by between difficulty and acceptance.
///
/// The first number is 1 for a problem that is not an easy one of the current
/// block, and 0 for all when no block is current. The rest is [Blocks.key].
typedef RankKey = (int, int, int) Function(Problem problem);

/// The [RankKey] for the [problems] that are ranked, with [solved] ones known.
///
/// When the tutor's rows cannot be read the last phase in [phaseFile] counts.
RankKey focusKey(
  Blocks blocks,
  Iterable<Problem> problems,
  Set<String> solved, {
  required TutorFiles tutor,
  required PhaseFile phaseFile,
}) {
  final curriculum = blocks.curriculum;
  final state =
      phaseOf(curriculum, problems, solved, tutor: tutor) ?? phaseFile.read();
  final current = state == null || state.phase == Phase.none
      ? -1
      : curriculum.units.indexWhere((unit) => unit.id == state.unit);
  return (problem) {
    final (waits, index) = blocks.key(problem.topics);
    final here = problem.difficulty == 'Easy' && index == current;
    return (current < 0 || here ? 0 : 1, waits, index);
  };
}
