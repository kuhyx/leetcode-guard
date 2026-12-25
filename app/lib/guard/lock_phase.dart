/// Which unit screen the lock shows (`_lock_phase.py`): read once per poll and
/// kept when it cannot be read. It only reads; nothing here pays.
library;

import 'dart:io';
import 'dart:math';

import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/review_file_watch.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_held.dart';
import 'package:leetcode_guard/guard/unit_view.dart';
import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/guard/view_phase.dart';

/// Picks a demo's screen: `theory`, `plan` (theory, no lessons yet), `solve`
/// or `none`.
const demoPhaseEnv = 'LEETCODE_GUARD_DEMO_PHASE';

/// The rows built at once, and checked live after a unit change.
const int initialRows = 2 * problemDisplayLimit;

/// The rows added at a time after those.
const int rowBatch = problemDisplayLimit;

const _demoSubject = 'leetcode-easy-algorithms-in-typescript';

class _DemoUnit implements UnitView {
  const new({
    required this.unit,
    required this.phase,
    required this.solved,
    required this.total,
    this.cardsTaught,
    this.cardsTotal,
    this.lessonsReady = true,
    this.minutesToday = 7,
    this.learnTarget,
    this.reviewTargets = const [],
  });

  @override
  final String unit;
  @override
  final Phase phase;
  @override
  final int solved;
  @override
  final int total;
  @override
  final int? cardsTaught;
  @override
  final int? cardsTotal;
  @override
  final bool lessonsReady;
  @override
  final int? minutesToday;
  @override
  final ModuleKey? learnTarget;
  @override
  final List<ModuleKey> reviewTargets;
  @override
  ModuleKey? get reworkTarget => reviewTargets.firstOrNull;
  @override
  UnitSource get source => UnitSource.live;
  @override
  int? get cardsUnreviewed => null;
  @override
  int? get cardsFlagged => null;
  @override
  Step get step => Step.learn;
  @override
  String? get fixCard => null;
}

/// A fixture screen on the first unit of [pool]; null for an unknown [name].
UnitView? demoPhase(String name, PoolResolution pool) {
  if (!const {'theory', 'plan', 'solve', 'none'}.contains(name)) return null;
  final blocks = pool.blocks;
  final units = [
    if (blocks != null)
      for (final problem in pool.problems) blocks.unitId(problem.topics),
  ];
  final unit = units.firstWhere((id) => id.isNotEmpty, orElse: () => '');
  final count = unit.isEmpty ? 0 : units.where((id) => id == unit).length;
  if (name == 'none') {
    return const _DemoUnit(
      unit: '',
      phase: Phase.none,
      solved: 0,
      total: 0,
      minutesToday: 0,
    );
  }
  final theory = name != 'solve';
  final target = (_demoSubject, unit);
  return _DemoUnit(
    unit: unit,
    phase: theory ? Phase.theory : Phase.solve,
    cardsTaught: theory ? 3 : 12,
    cardsTotal: 12,
    lessonsReady: name != 'plan',
    solved: theory ? 0 : 1,
    total: theory ? count : count + 1,
    learnTarget: theory ? target : null,
    reviewTargets: theory ? const [] : [target],
  );
}

/// How many rows to check live after a unit change; 0 otherwise. A unit's
/// problems can rank below the ones checked before the window opened.
int unitRows(ViewModel model, {required bool changed}) =>
    changed && model.screen.unitList
    ? min(model.problems.length, initialRows)
    : 0;

/// What one read saw: the screen (null = keep the last) and the due cards.
class PhaseRead {
  /// The answer of one read.
  const new(this.view, this.review);

  /// The unit.
  final UnitView? view;

  /// The due cards; null off the problems of a unit.
  final DueRead? review;
}

/// Owns the last screen read and the cards due in it.
class PhaseReader {
  /// Nothing read yet. [environment] and [which] find the demo's screen and
  /// the tutor.
  new(
    this.deps, {
    required this.demo,
    Map<String, String>? environment,
    this.which = findProgram,
    ReviewWatch? watch,
  }) : environment = environment ?? Platform.environment,
       _watch = watch ?? ReviewWatch(TutorFiles(deps.files.tutor, deps.key));

  /// What the lock is given.
  final LockDeps deps;

  /// Whether this is a demo, which never reads the tutor.
  final bool demo;

  /// The process environment.
  final Map<String, String> environment;

  /// Finds a program on `PATH`.
  final Which which;

  final ReviewWatch _watch;
  bool _noTutorWarned = false;
  bool _readWarned = false;
  bool _fellOpen = false;

  /// The last unit read; null until one is.
  UnitView? view;

  /// The cards due in it; null off the problems.
  DueRead? review;

  /// One step per watch tick: true brings the poll forward.
  late final DueFileWatch fileWatch = DueFileWatch(deps.files, fileMatters);

  /// Reads the files and stores nothing.
  PhaseRead readNow() {
    final read = _read();
    return PhaseRead(read, _readReview(read ?? view));
  }

  /// Stores [read]; whether the rows changed: a new unit, or review left.
  bool apply(PhaseRead read) {
    var changed = false;
    if (read.view case final next?) {
      changed = view == null || next.unit != view!.unit;
      view = next;
    }
    final wasReview = _reviewing;
    review = read.review;
    return changed || (wasReview && !_reviewing);
  }

  /// [readNow] and [apply].
  bool refresh() => apply(readNow());

  bool get _reviewing => review?.status == DueStatus.due;

  /// Whether a rewritten due file could change the screen.
  bool fileMatters() {
    final current = view;
    return !(demo ||
        _fellOpen ||
        current == null ||
        current.phase != Phase.solve ||
        current.reviewTargets.isEmpty);
  }

  /// The review could not be opened: the problems for the rest of the run, as a
  /// row that cannot open is a gate nobody can satisfy.
  void fallOpen() {
    if (_fellOpen) return;
    _fellOpen = true;
    guardLog('the review could not be opened: showing the solve rows');
  }

  DueRead? _readReview(UnitView? unit) {
    if (unit == null ||
        unit.phase != Phase.solve ||
        unit.reviewTargets.isEmpty) {
      return null;
    }
    if (demo) return const DueRead(DueStatus.clear);
    if (_fellOpen) return const DueRead(DueStatus.unknown);
    try {
      return _dueNow(unit.reviewTargets);
    } on Object catch (error, trace) {
      if (!_readWarned) {
        _readWarned = true;
        guardLog(
          'review due read raised; showing the solve rows: $error\n$trace',
        );
      }
      return const DueRead(DueStatus.unknown);
    }
  }

  DueRead _dueNow(List<ModuleKey> targets) {
    // A preview asks at the real time: a card due only tomorrow cannot be
    // reviewed now.
    final at = deps.preview ? DateTime.now() : deps.now();
    final answer = _watch.read(targets, at.millisecondsSinceEpoch);
    if (answer.status != DueStatus.due ||
        findTutor(deps.files, which: which, environment: environment) != null) {
      return answer;
    }
    if (!_noTutorWarned) {
      _noTutorWarned = true;
      guardLog('cards are due but there is no tutor to open');
    }
    return const DueRead(DueStatus.unknown);
  }

  UnitView? _read() {
    final name = environment[demoPhaseEnv] ?? '';
    if (demo && name.isNotEmpty) return demoPhase(name, deps.pool);
    try {
      return deps.phase?.call();
    } on Object catch (error, trace) {
      guardLog(
        'the theory phase could not be read; keeping the last: $error\n$trace',
      );
      return null;
    }
  }
}
