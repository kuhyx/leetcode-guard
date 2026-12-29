/// What one surface remembers besides its widgets.
library;

import 'package:leetcode_guard/guard/solve_steps.dart';
import 'package:leetcode_guard/guard/view_data.dart';

/// What the surface can call back into; a null one renders it inert.
class ViewHooks {
  /// The callbacks.
  const new({
    this.onOpen,
    this.onReveal,
    this.onEscape,
    this.onRework,
    this.onLearn,
    this.ticks,
  });

  /// Open was pressed on the row with this URL.
  final void Function(String url)? onOpen;

  /// The list grew to this many rows, which can now be verified.
  final void Function(int rows)? onReveal;

  /// The escape hatch was pressed; null builds no button.
  final void Function()? onEscape;

  /// The `?` was pressed on the row of this problem.
  final void Function(String slug)? onRework;

  /// The theory card's button was pressed, with this tutor route.
  final void Function(String route)? onLearn;

  /// The kept steps of each problem; null builds no steps.
  final StepTicks? ticks;
}

/// What the scrolling suggestion list was painted from.
class ProblemList {
  /// The rows last painted; rows built on scroll read them.
  List<ProblemLine> lines = const [];

  /// Whether the last paint was the problems screen, so later rows show `?`.
  bool reworkLive = false;

  /// How many rows from the top are shown; null on a list never re-shown.
  int? shown;

  /// The last fit: rows tall, and rows shown when fitted.
  (int, int) fitted = (0, 0);
}
