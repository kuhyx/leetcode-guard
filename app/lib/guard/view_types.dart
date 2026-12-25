/// What one surface remembers besides its widgets (`_view_types.py`).
///
/// The widget records (`RowWiring`, `UnitBar`, `PhaseWidgets`, `SurfaceDecor`,
/// `GuardView` and the widget lists of `ProblemList`) are Tk and have no twin.
/// The same goes for the whole of `_view_credit.py`: it only draws a logo on a
/// Tk canvas, so it is ported with no code.
library;

import 'package:leetcode_guard/guard/view_rows.dart';

/// What the surface can call back into; a null one renders it inert.
class ViewHooks {
  /// The callbacks.
  const new({
    this.onOpen,
    this.onReveal,
    this.onEscape,
    this.onRework,
    this.onLearn,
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
