/// The study strip: what the window shows while an exercise is open
/// (`_study_strip.py`, `_strip_buttons.py`).
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/strip_text.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/lock_window.dart';
import 'package:leetcode_guard/lock/strip_dots.dart';
import 'package:material_ui/material_ui.dart';

/// The whole strip. Its height is `stripHeight`.
class StripView extends StatelessWidget {
  /// Shows [text]; [hooks] has the two buttons.
  const new({
    required this.text,
    required this.theme,
    required this.hooks,
    super.key,
  });

  /// What it says.
  final StripText text;

  /// The sizes.
  final LockTheme theme;

  /// What the buttons do.
  final WindowHooks hooks;

  Widget _line(String line, TextStyle style) => SizedBox(
    height: theme.stripLine,
    child: Center(child: Text(line, style: style, maxLines: 1)),
  );

  @override
  Widget build(BuildContext context) {
    final grid = dotGrid(text.filled, text.hollow, width: stripWidth);
    final button = theme.body(AppPalette.onFill);
    final title = text.fastPathDown
        ? AppPalette.warning
        : AppPalette.textOnDark;
    return ColoredBox(
      color: AppPalette.inkRaised1,
      child: Column(
        children: [
          SizedBox(height: theme.sm),
          _line(text.title, theme.label(title)),
          if (text.headline.isNotEmpty)
            _line(text.headline, theme.body(AppPalette.accent)),
          SizedBox(height: theme.xs),
          if (grid.spots.isEmpty)
            SizedBox(
              height: checkHeight,
              child: Center(
                child: Text(
                  Glyph.solved,
                  style: theme.body(AppPalette.mutedOnDark),
                ),
              ),
            )
          else
            CustomPaint(
              size: Size(stripWidth.toDouble(), grid.height.toDouble()),
              painter: DotPainter(grid),
            ),
          SizedBox(height: theme.xs),
          SizedBox(
            height: theme.stripButton,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: theme.sm,
              children: [
                if (text.extraTab)
                  GlyphButton(
                    glyph: Glyph.otherTab,
                    tip: 'tab',
                    style: button,
                    onPressed: hooks.onTab,
                  ),
                GlyphButton(
                  glyph: Glyph.back,
                  tip: 'relock',
                  style: button,
                  onPressed: hooks.onBack,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Draws the dots.
class DotPainter extends CustomPainter {
  /// Of [grid].
  const new(this.grid);

  /// Where they are.
  final DotGrid grid;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = grid.diameter / 2;
    for (final (i, spot) in grid.spots.indexed) {
      final centre = spot + Offset(radius, radius);
      final full = i < grid.filled;
      canvas.drawCircle(
        centre,
        // The line of a hollow one lies on its edge.
        full ? radius + 1 : radius,
        Paint()
          ..color = full ? AppPalette.success : AppPalette.mutedOnDark
          ..style = full ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(DotPainter old) =>
      old.grid.filled != grid.filled ||
      old.grid.spots.length != grid.spots.length;
}
