/// The theory-first screens as data (`_viewmodel_phase.py`): which screen, its
/// card or bar, how tall. Reads nothing and decides nothing.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/theory_pool.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_held.dart';
import 'package:leetcode_guard/guard/unit_view.dart';
import 'package:leetcode_guard/guard/view_rows.dart';

/// Rows visible on a unit screen; the rest are reached by scrolling.
const phaseRows = 5;

/// Rows visible on the plain list.
const problemDisplayLimit = 8;

/// The theory screen's lead action.
class TheoryCard {
  /// A card ready to paint.
  const new({
    required this.title,
    required this.readyMark,
    required this.counts,
    required this.rate,
    required this.button,
    this.fraction,
    this.route,
  });

  /// The pencil and the unit id.
  final String title;

  /// [Glyph.notReady] while no lessons exist, else empty.
  final String readyMark;

  /// Taught of all cards, then those held, when the tutor reports any.
  final String counts;

  /// How full the bar is drawn; null draws it empty.
  final double? fraction;

  /// The minutes that buy one credit.
  final String rate;

  /// The button's sign.
  final String button;

  /// The tutor route the button opens; null without a target.
  final String? route;
}

/// The one row that replaces the problem rows while tutor cards are due.
class ReviewRow {
  /// [count] cards are due at [route].
  const new(this.route, this.count);

  /// What Open launches.
  final String route;

  /// How many cards are due.
  final int count;
}

/// Which screen the lock shows and what leads it.
class PhaseScreen {
  /// Without arguments, the plain list.
  const new({
    this.phase = Phase.none,
    this.unit = '',
    this.card,
    this.unitBar = '',
    this.rework,
    this.review,
  });

  /// The phase it shows.
  final Phase phase;

  /// The unit's id.
  final String unit;

  /// Theory only.
  final TheoryCard? card;

  /// Problems only: the unit and how many of its problems are solved.
  final String unitBar;

  /// Problems only: the module the rows' `?` sends the chat to.
  final ModuleKey? rework;

  /// Problems only, cards due: the row that stands in for the problems.
  final ReviewRow? review;

  /// Whether the list is narrowed to one unit's problems.
  bool get unitList => phase != Phase.none && unit.isNotEmpty;

  /// Whether the list is the unit's free Easy problems only.
  bool get easyOnly => phase == Phase.solve && unit.isNotEmpty;

  /// How many rows the viewport is tall.
  int get rows => unitList ? phaseRows : problemDisplayLimit;
}

String _count(int? value) => value == null ? Glyph.unknown : '$value';

double? _fraction(int? taught, int? total) {
  if (taught == null || total == null || total <= 0) return null;
  return min(1, max(0, taught / total));
}

/// The tutor route the learn button opens: the plan while no lesson exists,
/// else what the held cards ask for.
String? learnRoute(UnitView view) {
  final target = view.learnTarget;
  if (target == null) return null;
  final (subject, module) = target;
  if (!view.lessonsReady) return '/plan/$subject';
  if (view.step == Step.review) return reviewRoute(target);
  if (view.step == Step.edit) {
    final card = view.fixCard;
    if (card != null && card.isNotEmpty) return editRoute(subject, card);
  }
  return '/learn/$subject/$module';
}

/// The tutor route that opens one flagged card for editing.
String editRoute(String subject, String card) => '/edit/$subject/$card';

/// The tutor route that opens a module's due cards.
String reviewRoute(ModuleKey target) => '/review/${target.$1}/${target.$2}';

/// The tutor route of a row's `?`: the chat that adds cards to [target].
String reworkRoute(ModuleKey target, String slug) =>
    '/rework/${target.$1}/${target.$2}/$slug';

String _button(UnitView view) {
  if (!view.lessonsReady) return Glyph.plan;
  if (view.step == Step.review) return Glyph.review;
  if (view.step == Step.edit && (view.fixCard?.isNotEmpty ?? false)) {
    return Glyph.flagged;
  }
  return Glyph.learn;
}

/// A held count of zero, or an unknown one, adds nothing.
String _counts(UnitView view) {
  var text = '${_count(view.cardsTaught)} / ${_count(view.cardsTotal)}';
  for (final (glyph, held) in [
    (Glyph.review, view.cardsUnreviewed),
    (Glyph.flagged, view.cardsFlagged),
  ]) {
    if (held != null && held != 0) text += '  $glyph $held';
  }
  return text;
}

TheoryCard _card(UnitView view) => TheoryCard(
  title: '${Glyph.theoryPending}  ${view.unit}',
  readyMark: view.lessonsReady ? '' : Glyph.notReady,
  counts: _counts(view),
  fraction: _fraction(view.cardsTaught, view.cardsTotal),
  rate: '$minutesPerCredit${Glyph.minutes} ${Glyph.rate} 1${Glyph.credit}',
  button: _button(view),
  route: learnRoute(view),
);

/// The one row for [row]: no slug, so nothing asks LeetCode about it.
ProblemLine reviewLine(ReviewRow row) =>
    ProblemLine(label: '${Glyph.review}  ${row.count}', url: row.route);

/// Whether an Open press is the review row's.
bool isReviewRoute(String url) => url.startsWith('/review/');

/// The screen for [view]; null is the plain list. [review] only matters in the
/// problems phase, and only when cards are due: "none due" and "cannot check"
/// both leave the problem rows.
PhaseScreen buildPhaseScreen(UnitView? view, [DueRead? review]) {
  if (view == null || view.phase == Phase.none) return const PhaseScreen();
  if (view.phase == Phase.theory) {
    return PhaseScreen(phase: Phase.theory, unit: view.unit, card: _card(view));
  }
  final target = review?.status == DueStatus.due ? review?.target : null;
  final row = target == null
      ? null
      : ReviewRow(reviewRoute(target), review!.count);
  return PhaseScreen(
    phase: Phase.solve,
    unit: view.unit,
    unitBar: '${view.unit}  ${view.solved} / ${view.total}',
    rework: row == null ? view.reworkTarget : null,
    review: row,
  );
}
