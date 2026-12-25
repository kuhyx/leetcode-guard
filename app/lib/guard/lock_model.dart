/// What the lock's window shows, from the last poll (`_lock.py`).
library;

import 'package:leetcode_guard/guard/delayed_view.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_phase.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:leetcode_guard/guard/view_rows.dart';

/// Builds the [ViewModel]s of one lock.
class ModelBuilder {
  /// Over what [phases] last read.
  new(this.deps, this.phases);

  /// What the lock is given.
  final LockDeps deps;

  /// The unit and the due cards.
  final PhaseReader phases;

  /// The screen whose tutor did not open.
  Object? _refused;

  /// Everything shown now, with the notes [before] and [after] its own.
  ViewModel build(
    GateDecision decision,
    Ledger ledger,
    SolveProbe probe, {
    required bool showEscape,
    List<String> before = const [],
    List<String> after = const [],
  }) {
    final model = buildViewModel(
      decision,
      ViewSource(
        pool: deps.pool,
        auth: deps.auth,
        // Every unsolved problem: the list scrolls.
        limit: deps.pool.problems.length,
        solvedSlugs: _solved(ledger, probe),
        phase: phases.view,
        review: phases.review,
      ),
      probe,
      checkedAt: deps.now(),
      showEscape: showEscape,
    );
    return ViewModel(
      headline: model.headline,
      balanceLine: model.balanceLine,
      statusLine: model.statusLine,
      notes: [...before, ...model.notes, ...after],
      problems: model.problems,
      unlocked: model.unlocked,
      showEscape: model.showEscape,
      statusOk: model.statusOk,
      needed: model.needed,
      screen: _marked(model.screen),
    );
  }

  /// Both sources: the ledger outlives an expired sign-in, and the probe knows
  /// a solve before it is credited. A delayed check stays on the list until a
  /// solve at or after its offer.
  Set<String> _solved(Ledger ledger, SolveProbe probe) => viewSolved(
    {...ledger.solvedSlugs, for (final solve in probe.submissions) solve.slug},
    deps.pool.delayed,
    [
      for (final MapEntry(key: slug, value: credits) in ledgerCredits(
        ledger,
      ).entries)
        for (final credit in credits) (slug, credit.at),
      for (final solve in probe.submissions)
        (solve.slug, solve.timestamp.toDouble()),
    ],
  );

  /// The tutor did not open for the theory on [screen]: its button says so
  /// until something else is shown, not just until the next poll.
  void refuseLearn(PhaseScreen screen) => _refused = _contents(screen);

  PhaseScreen _marked(PhaseScreen screen) {
    final card = screen.card;
    if (card == null || _refused == null) return screen;
    if (_refused != _contents(screen)) {
      _refused = null;
      return screen;
    }
    return PhaseScreen(
      phase: screen.phase,
      unit: screen.unit,
      card: TheoryCard(
        title: card.title,
        readyMark: card.readyMark,
        counts: card.counts,
        rate: card.rate,
        button: Glyph.noEntry,
        fraction: card.fraction,
        route: card.route,
      ),
      unitBar: screen.unitBar,
      rework: screen.rework,
      review: screen.review,
    );
  }

  /// All that is written on [screen] but the button, to compare two of them.
  static Object _contents(PhaseScreen screen) => (
    screen.phase,
    screen.unit,
    screen.unitBar,
    screen.rework,
    (screen.review?.route, screen.review?.count),
    (
      screen.card?.title,
      screen.card?.readyMark,
      screen.card?.counts,
      screen.card?.rate,
      screen.card?.fraction,
      screen.card?.route,
    ),
  );
}
