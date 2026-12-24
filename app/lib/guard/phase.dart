/// Theory first: which unit is current, and what of it is left (`_phase.py`,
/// `_phase_inputs.py`).
///
/// The units go in teaching order. The current one is the first that is not
/// finished: its theory is not done, or one of its free Easy problems is not
/// solved. Premium problems do not count, since he cannot open them.
///
/// The theory comes from the tutor's signed rows and the solves from the
/// guard's own ledger. The problem list must be signed and whole, or an edited
/// one could say that every problem is solved.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

/// What is left of the current unit; the names are the signed file's words.
enum Phase {
  /// Its theory: the tutor may teach it, and those minutes pay.
  theory,

  /// Its problems; nothing is taught.
  solve,

  /// Every unit is finished.
  none,
}

/// Where he stands.
class PhaseState {
  /// The unit called [unit], in [phase].
  const new({
    this.unit = '',
    this.phase = Phase.none,
    this.subject = '',
    this.modules = const [],
    this.solved = 0,
    this.total = 0,
    this.doneAt,
  });

  /// The current unit's name; empty when all are finished.
  final String unit;

  /// What is left of it.
  final Phase phase;

  /// The tutor's subject for it.
  final String subject;

  /// The tutor's modules for it.
  final List<String> modules;

  /// How many of its free Easy problems are solved.
  final int solved;

  /// How many of those it has.
  final int total;

  /// In [Phase.solve]: when its theory was done, in seconds since 1970.
  /// Minutes up to then still pay.
  final double? doneAt;

  /// What the tutor may teach now.
  List<ModuleKey> get teachable => [
    if (phase == Phase.theory)
      for (final module in modules) (subject, module),
  ];
}

/// The current unit and what is left of it. [easy] has the free Easy problems
/// of each unit, [solved] the solved ones, [done] each module's state.
PhaseState decidePhase(
  Curriculum curriculum,
  List<Set<String>> easy,
  Set<String> solved,
  Map<ModuleKey, ModuleState> done,
) {
  for (final (index, unit) in curriculum.units.indexed) {
    final states = [
      for (final module in unit.modules) done[(unit.subject, module)],
    ];
    final taught = states.every((state) => state?.done ?? false);
    final problems = easy[index];
    if (taught && solved.containsAll(problems)) continue;
    return PhaseState(
      unit: unit.id,
      phase: taught ? Phase.solve : Phase.theory,
      subject: unit.subject,
      modules: unit.modules,
      solved: problems.intersection(solved).length,
      total: problems.length,
      doneAt: taught && states.isNotEmpty
          ? states.map((state) => state!.at).reduce(max)
          : null,
    );
  }
  return const PhaseState();
}

/// The free Easy problems of each unit.
List<Set<String>> easyByUnit(
  Curriculum curriculum,
  Iterable<Problem> problems,
) {
  final found = [for (final _ in curriculum.units) <String>{}];
  for (final problem in problems) {
    if (problem.difficulty != 'Easy' || problem.paidOnly) continue;
    final index = curriculum.unitIndex(problem.topics);
    if (index < found.length) found[index].add(problem.slug);
  }
  return found;
}

/// Where he stands now, or null, with a line in the log, when one of the
/// inputs cannot be read. Who asks then keeps the last signed phase.
PhaseState? gatherPhase({
  required Ledger ledger,
  required Curriculum? curriculum,
  required ProblemPool? pool,
  required TutorFiles tutor,
}) {
  final fault = switch ((curriculum, pool)) {
    (null, _) => 'no curriculum',
    (_, null) => 'no problem list',
    (_, ProblemPool(verified: false)) => 'problem list not signed or edited',
    (_, ProblemPool(complete: false)) => 'problem list incomplete',
    _ => null,
  };
  if (fault != null) {
    guardLog('$fault: the theory phase cannot be decided');
    return null;
  }
  return phaseOf(
    curriculum!,
    pool!.problems,
    ledger.trustedSolvedSlugs,
    tutor: tutor,
  );
}

/// Where he stands by these [problems] and [solved] ones and the tutor's
/// rows; null when those cannot be read.
PhaseState? phaseOf(
  Curriculum curriculum,
  Iterable<Problem> problems,
  Set<String> solved, {
  required TutorFiles tutor,
}) {
  final rows = tutor.signedRows(TutorFiles.moduleState, strict: true);
  if (rows == null) return null;
  return decidePhase(
    curriculum,
    easyByUnit(curriculum, problems),
    solved,
    TutorFiles.moduleStates(rows),
  );
}
