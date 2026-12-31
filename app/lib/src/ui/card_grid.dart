/// The tabs' card layout: one list on a phone, columns on a wide window.
///
/// The desktop app is a Chrome window on a 4K screen; one 720 px column
/// there left two thirds of the window empty. Below [kGridBreakpoint] the
/// layout is exactly the phone's list, so the primary platform never moves.
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/src/ui/card_pages.dart';
import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// A column never stretches wider than this, so a wide window keeps a
/// readable line length inside each card.
const kMaxContentWidth = 720.0;

/// Window width (logical px) from which cards go side by side.
const kGridBreakpoint = 1200.0;

/// Window width from which there are three columns.
const kThreeColumnBreakpoint = 1800.0;

/// Card columns for a window [width] logical pixels wide.
int gridColumns(double width) => width >= kThreeColumnBreakpoint
    ? 3
    : width >= kGridBreakpoint
    ? 2
    : 1;

/// The widest the tab content gets with [columns] columns: one column is
/// the old 720 px cap, each further one adds a column and the gap before it.
double contentMaxWidth(int columns) =>
    columns * kMaxContentWidth + (columns - 1) * AppSpacing.md;

/// No column is narrower than this. A window wide enough for columns gives
/// each far more; only a tab under a full-screen route is narrower, since it
/// keeps its old width while the window size it reads is already the new one.
const kMinColumnWidth = 360.0;

/// Window height (logical px) from which a one-column tab lists everything
/// instead of switching sections: nothing a phone has is this tall.
const kFitMaxHeight = 1400.0;

/// A tab's cards: a list in one column, else [gridColumns] columns filled in
/// reading order (card `i` goes to column `i % n`, of n columns).
class CardGrid extends StatelessWidget {
  /// Creates the layout; [header] and [footer] always span the full width.
  const new({
    required this.cards,
    this.header = const [],
    this.footer = const [],
    this.listKey,
    super.key,
  });

  /// The cards, in reading order.
  final List<Widget> cards;

  /// Full-width rows above the cards.
  final List<Widget> header;

  /// Full-width rows below the cards.
  final List<Widget> footer;

  /// Key of the scrollable, for tests that find it.
  final Key? listKey;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final columns = gridColumns(size.width);
    if (columns == 1 && size.height < kFitMaxHeight) {
      return CardPages(
        cards: cards,
        header: header,
        footer: footer,
        listKey: listKey,
      );
    }
    return ListView(
      key: listKey,
      padding: kGutter.add(AppPage.room),
      children: [
        ...header,
        if (columns == 1)
          ...cards
        else
          LayoutBuilder(
            builder: (context, constraints) => _columns(
              (constraints.maxWidth ~/ kMinColumnWidth).clamp(1, columns),
            ),
          ),
        ...footer,
      ],
    );
  }

  Widget _columns(int count) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var c = 0; c < count; c++) ...[
        if (c > 0) const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (var i = c; i < cards.length; i += count) cards[i]],
          ),
        ),
      ],
    ],
  );
}
