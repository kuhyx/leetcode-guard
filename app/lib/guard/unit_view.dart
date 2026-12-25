/// What the lock shows about the current unit (`_phase_view.py`), read again
/// for every repaint (`_unit_view.py`).
///
/// The unit, its phase and today's minutes come from what the credits are paid
/// by. The cards come from files of the tutor that are not signed, so **this is
/// only ever shown**: nothing that decides, charges or pays may import it.
library;

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/theory.dart';
import 'package:leetcode_guard/guard/theory_pool.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_held.dart';

/// Where a [UnitView] comes from.
enum UnitSource {
  /// Decided now, from the signed files.
  live,

  /// The last signed phase; its counts are not known.
  held,

  /// Not even that could be read.
  unknown,
}

/// The current unit and what the lock leads with.
class UnitView {
  const new _(
    this._state, {
    required this.source,
    this.minutesToday,
    this.cardsTaught,
    this.cardsTotal,
    this.lessonsReady = false,
    this.learnTarget,
    this.cardsUnreviewed,
    this.cardsFlagged,
    this.step = Step.learn,
    this.fixCard,
  });

  /// The view on [day], by [ledgerPath] when it is not the real ledger (a
  /// demo). Never throws: when something cannot be read or goes
  /// wrong, the last signed phase is shown, with no counts and no cards.
  factory read({
    required GuardFiles files,
    required HmacKey? key,
    required Curriculum? curriculum,
    required Day day,
    String? ledgerPath,
  }) {
    final phaseFile = PhaseFile(files.phase, key);
    try {
      final live = _live(
        Ledger.load(ledgerPath ?? files.ledger, key),
        files,
        key,
        curriculum,
        day,
        phaseFile,
      );
      if (live != null) return live;
    } on Object catch (error, trace) {
      guardLog(
        'unit view failed, holding the last signed phase: $error\n$trace',
      );
    }
    try {
      final state = phaseFile.read();
      if (state != null) {
        return UnitView._(
          state,
          source: UnitSource.held,
          learnTarget: _learnTarget(state, const {}),
        );
      }
    } on Object catch (error, trace) {
      guardLog('last signed phase unreadable, showing none: $error\n$trace');
    }
    return const UnitView._(PhaseState(), source: UnitSource.unknown);
  }

  static UnitView? _live(
    Ledger ledger,
    GuardFiles files,
    HmacKey? key,
    Curriculum? curriculum,
    Day day,
    PhaseFile phaseFile,
  ) {
    final tutor = TutorFiles(files.tutor, key);
    final state = gatherPhase(
      ledger: ledger,
      curriculum: curriculum,
      pool: ProblemPool.load(files.pool, key),
      tutor: tutor,
    );
    if (state == null) return null;
    final minutes = payingPool(
      state,
      ledger,
      day: day,
      curriculum: curriculum,
      tutor: tutor,
      phaseFile: phaseFile,
    )?.total;
    final cards = state.modules.isEmpty
        ? null
        : TutorCards(tutor).modules(state.subject, state.modules);
    final target = _learnTarget(
      state,
      TutorFiles.moduleStates(
        tutor.signedRows(TutorFiles.moduleState, strict: true) ?? const [],
      ),
    );
    final all = target == null ? null : Held.read(tutor, state.subject);
    final counts = all == null ? null : Held.counts(all, state.modules);
    final (step, fixCard) = (all?[target?.$2] ?? const Held()).step;
    return UnitView._(
      state,
      source: UnitSource.live,
      minutesToday: minutes,
      cardsTaught: cards?.values.fold<int>(0, (sum, one) => sum + one.taught),
      cardsTotal: cards?.values.fold<int>(0, (sum, one) => sum + one.live),
      lessonsReady: (cards?[target?.$2]?.live ?? 0) > 0,
      learnTarget: target,
      cardsUnreviewed: counts?.unreviewed,
      cardsFlagged: counts?.flagged,
      step: step,
      fixCard: fixCard,
    );
  }

  /// The first module that is not [done]; the first one if all read done.
  static ModuleKey? _learnTarget(
    PhaseState state,
    Map<ModuleKey, ModuleState> done,
  ) {
    if (state.phase != Phase.theory || state.modules.isEmpty) return null;
    final keys = [for (final module in state.modules) (state.subject, module)];
    return [
      ...keys.where((key) => !(done[key]?.done ?? false)),
      keys.first,
    ].first;
  }

  final PhaseState _state;

  /// Where this comes from: the lock shows unknown counts as 0, the read-only
  /// surfaces show that they are unknown.
  final UnitSource source;

  /// Today's minutes that pay, [minutesPerCredit] of them one credit; null when
  /// that cannot be checked.
  final int? minutesToday;

  /// How many of the unit's cards are taught; null when not known.
  final int? cardsTaught;

  /// How many cards the unit has; null when not known.
  final int? cardsTotal;

  /// Whether the [learnTarget] has cards, so that a lesson can start.
  final bool lessonsReady;

  /// Theory: the module that the learn button opens.
  final ModuleKey? learnTarget;

  /// Theory: the taught cards with no review yet, which keep their module from
  /// being done; null when not known.
  final int? cardsUnreviewed;

  /// Theory: those marked as wrong, which the reviews skip until they are
  /// corrected; null when not known.
  final int? cardsFlagged;

  /// Theory: what the button does for the [learnTarget].
  final Step step;

  /// The card to correct when [step] is [Step.edit].
  final String? fixCard;

  /// The unit's id; empty when none is current.
  String get unit => _state.unit;

  /// What he does in the unit now.
  Phase get phase => _state.phase;

  /// How many of the unit's easy problems are solved.
  int get solved => _state.solved;

  /// How many easy problems the unit has.
  int get total => _state.total;

  /// Problems: where cards to do again go, the unit's first module.
  ModuleKey? get reworkTarget => reviewTargets.firstOrNull;

  /// Problems: every module of the unit; a review looks for due cards here
  /// first.
  List<ModuleKey> get reviewTargets => [
    if (phase == Phase.solve)
      for (final module in _state.modules) (_state.subject, module),
  ];
}
