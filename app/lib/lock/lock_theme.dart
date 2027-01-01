/// The sizes and the button of the lock's window; the colours are the design
/// system's.
library;

import 'dart:math';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// The lock's colours: those of the dark theme, on every screen.
final ColorScheme lockColors = buildDarkTheme().colorScheme;

/// The lock's colours of right, careful and wrong.
const lockStatus = AppStatusColors.standard();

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

  /// The height of one row of the list: a button and the space around it.
  double get row => AppButtonSize.touch + 2 * xs;

  /// The height of a line of the study strip.
  double get stripLine => _space(24);
}

/// A button with a sign on it, and one word when the mouse rests on it. It has
/// the one size of every button, on a low monitor too.
class GlyphButton extends StatelessWidget {
  /// Without [onPressed] it cannot be pressed.
  const new({
    required this.icon,
    required this.tip,
    required this.onPressed,
    this.tone,
    this.quiet = false,
    super.key,
  });

  /// The sign.
  final IconData icon;

  /// The word.
  final String tip;

  /// What the button means when it is not a plain action.
  final AppButtonTone? tone;

  /// Whether it is the other action of a pair, without the gold.
  final bool quiet;

  /// What a press does.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final sign = Icon(icon);
    // Merged, so the button is spoken by the tip and not left unnamed.
    return MergeSemantics(
      child: Tooltip(
        message: tip,
        waitDuration: const Duration(milliseconds: 500),
        child: quiet
            ? OutlinedButton(onPressed: onPressed, child: sign)
            : FilledButton(
                onPressed: onPressed,
                style: tone == null ? null : AppButton.filled(tone!),
                child: sign,
              ),
      ),
    );
  }
}
