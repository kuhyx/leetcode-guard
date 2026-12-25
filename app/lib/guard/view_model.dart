/// Everything the lock shows, as signs and numbers (`_viewmodel.py`): one
/// decision, pool and probe in, one [ViewModel] out. No words.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/view_marks.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:leetcode_guard/guard/view_rows.dart';

/// The full content of the lock at one moment.
class ViewModel {
  /// The marks of one repaint.
  const new({
    required this.headline,
    required this.balanceLine,
    required this.statusLine,
    required this.notes,
    required this.problems,
    required this.unlocked,
    required this.showEscape,
    this.statusOk = true,
    this.needed = 0,
    this.screen = const PhaseScreen(),
  });

  /// The biggest mark, beside the drawn padlock.
  final String headline;

  /// Credits, today's price and debt.
  final String balanceLine;

  /// What the poller last saw, and when.
  final String statusLine;

  /// The warning marks.
  final List<String> notes;

  /// The rows.
  final List<ProblemLine> problems;

  /// Whether the gate is open.
  final bool unlocked;

  /// Whether the escape hatch is offered.
  final bool showEscape;

  /// False when LeetCode cannot be checked: a blind gate must never look like
  /// a watching one.
  final bool statusOk;

  /// How many credits are missing.
  final int needed;

  /// The theory card, the problems bar or neither.
  final PhaseScreen screen;
}

/// The rows of [pool] without what is solved by now, narrowed to [unit] and,
/// with [easyOnly], to its free Easy ones. A unit with nothing left falls back
/// to more, so that the Open buttons never all go away.
Rows buildProblemLines(
  PoolResolution pool, {
  required int limit,
  Set<String> solvedSlugs = const {},
  String unit = '',
  bool easyOnly = false,
}) {
  var own = unitProblems(pool, unit, easyOnly: easyOnly);
  var rows = formatLines(
    own,
    pool,
    limit,
    solvedSlugs,
    narrowed: unit.isNotEmpty,
  );
  if (easyOnly && !identical(own, pool.problems)) {
    noteEasyFallback(unit, empty: rows.lines.isEmpty);
    if (rows.lines.isEmpty) {
      own = unitProblems(pool, unit);
      rows = formatLines(own, pool, limit, solvedSlugs, narrowed: true);
    }
  }
  if (rows.lines.isNotEmpty || identical(own, pool.problems)) return rows;
  return formatLines(pool.problems, pool, limit, solvedSlugs, narrowed: false);
}

/// The screen, its rows and the titles a solve removed; the one way the lock
/// and the snapshot share.
({PhaseScreen screen, List<ProblemLine> lines, List<String> dropped}) lockRows(
  ViewSource source,
) {
  final screen = buildPhaseScreen(source.phase, source.review);
  final (:lines, :dropped) = buildProblemLines(
    source.pool,
    limit: source.limit,
    solvedSlugs: source.solvedSlugs,
    unit: screen.unitList ? screen.unit : '',
    easyOnly: screen.easyOnly,
  );
  final review = screen.review;
  return (
    screen: screen,
    // Review first. What was dropped stays, so a solve is still acknowledged.
    lines: review == null ? lines : [reviewLine(review)],
    dropped: dropped,
  );
}

/// One circle per credit owed; a free day has its own sign, so that it never
/// reads as opened by credit.
String _headline(GateDecision decision) => switch (decision.state) {
  GateState.notStarted => Glyph.notStarted,
  GateState.sickDay => Glyph.sick,
  GateState.focusDay => Glyph.focus,
  GateState.clockUntrusted => Glyph.clockBack,
  GateState.insufficient => dots(decision.needed),
  GateState.alreadyCharged ||
  GateState.chargedNow ||
  GateState.freeDay => Glyph.solved,
};

/// A charge decided now is not yet in the ledger, so it is taken off here.
int _remaining(GateDecision decision) => decision.state == GateState.chargedNow
    ? decision.balance.available - decision.cost
    : decision.balance.available;

String _balanceLine(GateDecision decision) {
  final cost = decision.cost;
  final extra = min(decision.debt.surchargeOn(decision.day), cost);
  var today = '${Glyph.today} $cost';
  if (extra != 0) today = '$today (${cost - extra}+$extra${Glyph.debt})';
  final outstanding = decision.debt.outstanding;
  return [
    '${Glyph.credit} ${_remaining(decision)}',
    today,
    if (outstanding != 0) '${Glyph.debt} $outstanding',
  ].join(Glyph.sep);
}

String _statusLine(SolveProbe probe, DateTime checkedAt) {
  String two(int number) => '$number'.padLeft(2, '0');
  final stamp =
      '${two(checkedAt.hour)}:${two(checkedAt.minute)}:'
      '${two(checkedAt.second)}';
  return '${probe.usable ? Glyph.watching : Glyph.blind} $stamp';
}

/// Assembles the whole lock; [checkedAt] is when [probe] was made.
ViewModel buildViewModel(
  GateDecision decision,
  ViewSource source,
  SolveProbe probe, {
  required DateTime checkedAt,
  bool showEscape = false,
}) {
  final (:screen, :lines, :dropped) = lockRows(source);
  return ViewModel(
    headline: _headline(decision),
    balanceLine: _balanceLine(decision),
    statusLine: acceptedPrefix(dropped) + _statusLine(probe, checkedAt),
    notes: notesFor(decision, source),
    problems: lines,
    unlocked: !decision.state.locked,
    showEscape: showEscape,
    statusOk: probe.usable,
    needed: decision.needed,
    screen: screen,
  );
}
