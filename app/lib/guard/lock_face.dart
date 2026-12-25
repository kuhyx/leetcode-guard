/// What the lock shows, and what study mode asks of it (`_lock.py`,
/// `_lock_poll.py`).
library;

import 'dart:async';

import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_extras.dart';
import 'package:leetcode_guard/guard/lock_model.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/lock_phase.dart';
import 'package:leetcode_guard/guard/lock_release.dart';
import 'package:leetcode_guard/guard/lock_reveal.dart';
import 'package:leetcode_guard/guard/lock_work.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/view_model.dart';

/// The screen of one run of the lock. `LockSession` adds how it goes on and
/// how it ends.
abstract class LockFace implements LockHost {
  /// Takes what every screen is drawn from.
  new(
    this.deps,
    this.run,
    this.screen, {
    required this.work,
    required this.phases,
  }) : lastProbe = deps.probe;

  @override
  final LockDeps deps;

  @override
  final RunState run;

  @override
  final LockScreen screen;

  /// The ledger and the verdict.
  final LockWork work;

  /// The unit and the due cards.
  final PhaseReader phases;

  /// Study mode.
  late final StudyMode study;

  /// Checks the rows that were scrolled to.
  late final Reveal reveal = Reveal(
    deps,
    run,
    rows: () => model.problems,
    onSolved: () {
      if (!released) paint(lastProbe);
    },
  );

  /// The forms and the outage.
  late final WaysOut ways = WaysOut(
    deps,
    run,
    screen,
    blind: () => blind,
    settle: settle,
    release: () => unawaited(release(deps.probe)),
  );

  late final ModelBuilder _models = ModelBuilder(deps, phases);

  /// The newest check that left the day locked.
  SolveProbe lastProbe;

  /// Whether the unlocked screen is up: nothing is painted over it.
  bool released = false;

  @override
  late ViewModel model;

  /// How long every check in a row has failed.
  Duration get blind;

  /// Shows the unlocked screen for [probe] for a moment, then lets go.
  Future<void> release(SolveProbe probe);

  /// Marks today as paid by [source], which is not a solve.
  void settle(String source) => work.settle(source);

  /// Whether the window shows the way to a form.
  bool get offersEscape => ways.offered;

  /// Notes to show above the gate's own.
  List<String> get firstNotes => const [];

  @override
  Ledger get ledger => work.ledger;

  @override
  DueRead? get review => phases.review;

  @override
  bool get remembersStudy => true;

  @override
  GateDecision decision() => work.decision();

  /// The screen as it is now, after [probe].
  ViewModel build(SolveProbe probe) => _models.build(
    decision(),
    ledger,
    probe,
    showEscape: offersEscape,
    before: firstNotes,
    after: [?ways.outage.note],
  );

  /// Builds that screen and shows it.
  void paint(SolveProbe probe) => screen.paint(model = build(probe));

  /// The one repaint of a locked screen: [read] is what the poll found on
  /// disk, [counts] the dots it counted.
  void repaint({PhaseRead? read, ({int hollow, int? filled})? counts}) {
    if (released || run.closed) return;
    final changed = read == null ? phases.refresh() : phases.apply(read);
    paint(lastProbe);
    reveal.show(unitRows(model, changed: changed));
    study.refreshStrip(counts);
    background('leaving the tutor', study.returnWhenLearnt);
  }

  /// Something in the window failed: says so on it, and goes on. Never throws,
  /// since the way out runs past it.
  void failed(Object error, [StackTrace? trace]) {
    guardLog('an error inside the lock: $error\n${trace ?? ''}');
    try {
      screen.warn(Glyph.blind);
    } on Object catch (again) {
      guardLog('and the window could not say so: $again');
    }
  }

  @override
  void say(String message, {String? url}) {
    guardLog('study mode: $message ${url ?? ''}'.trimRight());
    screen.warn(url == null ? Glyph.blind : '${Glyph.blind} $url');
  }

  @override
  void fallOpenReview() {
    phases.fallOpen();
    repaint();
  }

  @override
  void learnUnavailable(String reason) {
    _models.refuseLearn(model.screen);
    if (!released) paint(lastProbe);
    say(reason);
  }
}
