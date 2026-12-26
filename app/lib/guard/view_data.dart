/// What one lock screen holds, with no file or platform code behind it, so
/// that the phone and web app can draw it too.
library;

import 'package:leetcode_guard/guard/glyphs.dart';

/// What is left of the current unit; the names are the signed file's words.
enum Phase {
  /// Its theory: the tutor may teach it, and those minutes pay.
  theory,

  /// Its problems; nothing is taught.
  solve,

  /// Every unit is finished.
  none,
}

/// A tutor subject and one of its modules.
typedef ViewModule = (String subject, String module);

/// One suggested problem, ready to show.
class ProblemLine {
  /// A row; [url] is a tutor route for the review row.
  const new({
    required this.label,
    required this.url,
    this.slug = '',
    this.mark = '',
    this.difficulty = '',
    this.delayed = false,
  });

  /// The row number and the problem's title.
  final String label;

  /// What Open opens.
  final String url;

  /// Which problem this is.
  final String slug;

  /// The credit it is worth and the acceptance rate.
  final String mark;

  /// `Easy`, `Medium` or `Hard`: picks the colour, never shown.
  final String difficulty;

  /// Whether it is a delayed check.
  final bool delayed;
}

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
  final ViewModule? rework;

  /// Problems only, cards due: the row that stands in for the problems.
  final ReviewRow? review;

  /// Whether the list is narrowed to one unit's problems.
  bool get unitList => phase != Phase.none && unit.isNotEmpty;

  /// Whether the list is the unit's free Easy problems only.
  bool get easyOnly => phase == Phase.solve && unit.isNotEmpty;

  /// How many rows the viewport is tall.
  int get rows => unitList ? phaseRows : problemDisplayLimit;
}

/// The tutor route of a row's `?`: the chat that adds cards to [target].
String reworkRoute(ViewModule target, String slug) =>
    '/rework/${target.$1}/${target.$2}/$slug';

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
