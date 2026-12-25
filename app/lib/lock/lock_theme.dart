/// The sizes and the button of the lock's window (`gatelock/_theme.py`,
/// `_density.py`); the colours are the design system's.
library;

import 'dart:math';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// The type and the space on one monitor.
class LockTheme {
  /// A monitor of [height] pixels; a low one gets everything smaller.
  const new(double height) : _scale = height < 768 ? 0.7 : 1;

  final double _scale;

  TextStyle _type(double size, Color color, {bool bold = false}) => TextStyle(
    fontFamily: 'Arial',
    // Else the arrows come from the colour emoji font.
    fontFamilyFallback: const ['DejaVu Sans', 'DejaVuSansMono'],
    fontSize: max(11, (size * _scale).roundToDouble()),
    fontWeight: bold ? FontWeight.bold : FontWeight.normal,
    color: color,
    decoration: TextDecoration.none,
  );

  double _space(double size) => max(2, (size * _scale).roundToDouble());

  /// The biggest mark.
  TextStyle display(Color color) => _type(32, color, bold: true);

  /// Signs on buttons, and headings.
  TextStyle title(Color color, {bool bold = false}) =>
      _type(24, color, bold: bold);

  /// The sign on the button that opens the tutor.
  TextStyle learn(Color color) => _type(48, color, bold: true);

  /// Counts.
  TextStyle subtitle(Color color, {bool bold = false}) =>
      _type(20, color, bold: bold);

  /// Ordinary text.
  TextStyle body(Color color) => _type(16, color);

  /// The heading of the study strip.
  TextStyle label(Color color) => _type(14, color, bold: true);

  /// The smallest text.
  TextStyle caption(Color color) => _type(12, color);

  /// 4 px.
  double get xs => _space(4);

  /// 8 px.
  double get sm => _space(8);

  /// 16 px.
  double get md => _space(16);

  /// 24 px.
  double get lg => _space(24);

  /// 32 px.
  double get xl => _space(32);

  /// The height of one row of the list.
  double get row => _space(44);

  /// The height of a line of the study strip.
  double get stripLine => _space(24);

  /// The height of the study strip's buttons.
  double get stripButton => _space(32);
}

/// A button with a sign on it, and one word when the mouse rests on it.
class GlyphButton extends StatelessWidget {
  /// Without [onPressed] it cannot be pressed.
  const new({
    required this.glyph,
    required this.tip,
    required this.style,
    required this.onPressed,
    this.fill = AppPalette.accent,
    super.key,
  });

  /// The sign.
  final String glyph;

  /// The word.
  final String tip;

  /// How the sign is drawn.
  final TextStyle style;

  /// The colour of the button.
  final Color fill;

  /// What a press does.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize!;
    return Tooltip(
      message: tip,
      waitDuration: const Duration(milliseconds: 500),
      child: TextButton(
        onPressed: onPressed,
        // one-look: the look of gatelock/_theme.py; a low screen gets it smaller
        style: TextButton.styleFrom(
          backgroundColor: fill,
          foregroundColor: style.color,
          textStyle: style,
          minimumSize: Size(size * 2.2, size * 1.5),
          padding: EdgeInsets.symmetric(horizontal: size / 3),
          shape: const RoundedRectangleBorder(),
          splashFactory: NoSplash.splashFactory,
          tapTargetSize:
              MaterialTapTargetSize.shrinkWrap, // one-look: lock window
        ),
        child: Text(glyph),
      ),
    );
  }
}
