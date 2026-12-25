/// What leads the list: the theory card with the button that opens the tutor,
/// or the unit whose problems are shown.
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:material_ui/material_ui.dart';

/// How wide the bar of the theory card is.
const barWidth = 384.0;

/// The card, the unit's line, or nothing.
class PhaseSlot extends StatelessWidget {
  /// For [screen]; [onLearn] gets the tutor's route.
  const new({
    required this.screen,
    required this.theme,
    required this.onLearn,
    super.key,
  });

  /// Which screen the lock shows.
  final PhaseScreen screen;

  /// The sizes.
  final LockTheme theme;

  /// Opens the tutor.
  final void Function(String route)? onLearn;

  @override
  Widget build(BuildContext context) {
    final card = screen.card;
    if (card != null) {
      return TheoryPanel(card: card, theme: theme, onLearn: onLearn);
    }
    if (screen.unitBar.isEmpty) return const SizedBox.shrink();
    return Container(
      color: AppPalette.inkRaised1,
      padding: EdgeInsets.symmetric(horizontal: theme.md, vertical: theme.xs),
      child: Row(
        spacing: theme.md,
        children: [
          Text(
            Glyph.solved,
            style: theme.subtitle(AppPalette.success, bold: true),
          ),
          Text(screen.unitBar, style: theme.subtitle(AppPalette.textOnDark)),
        ],
      ),
    );
  }
}

/// The unit to be learnt first.
class TheoryPanel extends StatelessWidget {
  /// Shows [card].
  const new({
    required this.card,
    required this.theme,
    required this.onLearn,
    super.key,
  });

  /// What it says.
  final TheoryCard card;

  /// The sizes.
  final LockTheme theme;

  /// Opens the tutor.
  final void Function(String route)? onLearn;

  @override
  Widget build(BuildContext context) {
    final route = card.route;
    final learn = onLearn;
    return Container(
      color: AppPalette.inkRaised1,
      padding: EdgeInsets.symmetric(horizontal: theme.lg, vertical: theme.md),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: theme.sm,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: theme.sm,
                children: [
                  Text(
                    card.title,
                    style: theme.title(AppPalette.textOnDark, bold: true),
                  ),
                  if (card.readyMark.isNotEmpty)
                    Text(
                      card.readyMark,
                      style: theme.title(AppPalette.warning, bold: true),
                    ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: theme.md,
                children: [
                  Container(
                    width: barWidth,
                    height: 12,
                    color: AppPalette.ink,
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: card.fraction ?? 0,
                      heightFactor: 1,
                      child: const ColoredBox(color: AppPalette.accent),
                    ),
                  ),
                  Text(
                    card.counts,
                    style: theme.subtitle(AppPalette.textOnDark),
                  ),
                ],
              ),
              Text(card.rate, style: theme.body(AppPalette.accent)),
            ],
          ),
          if (route != null && learn != null)
            GlyphButton(
              icon: _icon(card.button),
              tip: 'learn',
              // The tutor could not be opened: that stays in sight.
              tone: card.button == Glyph.noEntry ? AppButtonTone.danger : null,
              onPressed: () => learn(route),
            ),
        ],
      ),
    );
  }
}

/// The icon of the button that [sign] names.
IconData _icon(String sign) => switch (sign) {
  Glyph.review => Icons.refresh,
  Glyph.flagged => Icons.flag,
  Glyph.plan => Icons.menu,
  Glyph.noEntry => Icons.block,
  _ => Icons.play_arrow,
};
