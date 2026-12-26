/// What the lock shows, in order: the one column the PC window and the phone
/// both draw.
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/view_data.dart';
import 'package:leetcode_guard/guard/view_types.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/padlock.dart';
import 'package:leetcode_guard/lock/phase_card.dart';
import 'package:leetcode_guard/lock/problem_list.dart';
import 'package:material_ui/material_ui.dart';

/// Padlock, balance, the unit's card, the rows, then [status] and the notes.
class LockCard extends StatelessWidget {
  /// Shows [model]; [hooks] are what its buttons do.
  const new({
    required this.model,
    required this.theme,
    required this.hooks,
    this.status,
    this.refused = const {},
    super.key,
  });

  /// What to show.
  final ViewModel model;

  /// The sizes.
  final LockTheme theme;

  /// The buttons.
  final ViewHooks hooks;

  /// The line under the rows; the phone has none.
  final Widget? status;

  /// Links nothing took: their buttons say so.
  final Set<String> refused;

  Widget _text(String text, TextStyle style) =>
      Text(text, style: style, textAlign: TextAlign.center);

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: theme.md,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: theme.md,
        children: [
          Padlock(open: model.unlocked),
          Flexible(
            child: Text(
              model.headline,
              style: theme.display(AppPalette.textOnDark),
            ),
          ),
        ],
      ),
      _text(model.balanceLine, theme.subtitle(AppPalette.accent)),
      if (model.screen.card != null || model.screen.unitBar.isNotEmpty)
        PhaseSlot(
          screen: model.screen,
          theme: theme,
          onLearn: hooks.onLearn,
          refused: refused,
        ),
      ProblemRows(model: model, theme: theme, hooks: hooks, refused: refused),
      ?status,
      if (model.notes.isNotEmpty)
        _text(model.notes.join(Glyph.sep), theme.body(AppPalette.warning)),
    ],
  );
}
