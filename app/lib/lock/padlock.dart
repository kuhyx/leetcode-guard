/// The padlock beside the headline (`_view_icons.py`). It is drawn, because the
/// padlock character is a colour emoji.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// How big it is.
const padlockSize = 56.0;

/// A closed red padlock, or an open green one: the shape says it as well as
/// the colour.
class Padlock extends StatelessWidget {
  /// Open when [open].
  const new({required this.open, super.key});

  /// Whether the gate is open.
  final bool open;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(padlockSize),
    painter: PadlockPainter(open: open),
  );
}

/// Draws the padlock.
class PadlockPainter extends CustomPainter {
  /// Open when [open].
  const new({required this.open});

  /// Whether the shackle is lifted, with its left leg out.
  final bool open;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final colour = open ? AppPalette.success : AppPalette.danger;
    final fill = Paint()..color = colour;
    final line = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = side * 0.1;
    final bodyTop = side * 0.54;
    final arch = Rect.fromLTWH(
      side * 0.3,
      side * (open ? 0.08 : 0.22),
      side * 0.4,
      side * 0.4,
    );
    canvas
      ..drawRect(
        Rect.fromLTRB(side * 0.14, bodyTop, side * 0.86, side - 2),
        fill,
      )
      ..drawArc(arch, 3.141592653589793, 3.141592653589793, false, line)
      ..drawLine(arch.centerRight, Offset(arch.right, bodyTop), line);
    if (!open) {
      canvas.drawLine(arch.centerLeft, Offset(arch.left, bodyTop), line);
    }
    canvas.drawCircle(
      Offset(side / 2, (bodyTop + side) / 2),
      side * 0.07,
      Paint()..color = AppPalette.ink,
    );
  }

  @override
  bool shouldRepaint(PadlockPainter old) => old.open != open;
}
