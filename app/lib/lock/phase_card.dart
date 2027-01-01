/// What leads the list: the theory card with the button that opens the tutor,
/// or the unit whose problems are shown.
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/view_data.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:material_ui/material_ui.dart';

/// How wide the bar of the theory card is.
const barWidth = 384.0;

/// Key of the card's button: the tutor's next thing to do.
const kLockPlayKey = Key('lock-play');

/// The card, the unit's line, or nothing.
class PhaseSlot extends StatelessWidget {
  /// For [screen]; [onLearn] gets the tutor's route.
  const new({
    required this.screen,
    required this.theme,
    required this.onLearn,
    this.refused = const {},
    super.key,
  });

  /// Which screen the lock shows.
  final PhaseScreen screen;

  /// The sizes.
  final LockTheme theme;

  /// Opens the tutor.
  final void Function(String route)? onLearn;

  /// Links nothing took.
  final Set<String> refused;

  @override
  Widget build(BuildContext context) {
    final card = screen.card;
    if (card != null) {
      return TheoryPanel(
        card: card,
        theme: theme,
        onLearn: onLearn,
        refused: refused,
      );
    }
    if (screen.unitBar.isEmpty) return const SizedBox.shrink();
    return Container(
      color: lockColors.surfaceContainer,
      padding: EdgeInsets.symmetric(horizontal: theme.md, vertical: theme.xs),
      child: Row(
        spacing: theme.md,
        children: [
          Text(
            Glyph.solved,
            style: theme.subtitle(lockStatus.success, bold: true),
          ),
          Flexible(
            child: Text(
              screen.unitBar,
              style: theme.subtitle(lockColors.onSurface),
            ),
          ),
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
    this.refused = const {},
    super.key,
  });

  /// What it says.
  final TheoryCard card;

  /// The sizes.
  final LockTheme theme;

  /// Opens the tutor.
  final void Function(String route)? onLearn;

  /// Links nothing took.
  final Set<String> refused;

  @override
  Widget build(BuildContext context) {
    final route = card.route;
    final learn = onLearn;
    return Container(
      color: lockColors.surfaceContainer,
      padding: EdgeInsets.symmetric(horizontal: theme.lg, vertical: theme.md),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: theme.md,
        children: [
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: theme.sm,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: theme.sm,
                  children: [
                    Flexible(
                      child: Text(
                        card.title,
                        style: theme.title(lockColors.onSurface, bold: true),
                      ),
                    ),
                    if (card.readyMark.isNotEmpty)
                      Text(
                        card.readyMark,
                        style: theme.title(lockStatus.warning, bold: true),
                      ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: theme.md,
                  children: [
                    Flexible(
                      child: Container(
                        width: barWidth,
                        height: 12,
                        color: lockColors.surface,
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: card.fraction ?? 0,
                          heightFactor: 1,
                          child: ColoredBox(color: lockColors.primary),
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        card.counts,
                        style: theme.subtitle(lockColors.onSurface),
                      ),
                    ),
                  ],
                ),
                Text(card.rate, style: theme.body(lockColors.primary)),
              ],
            ),
          ),
          if (route != null && learn != null)
            GlyphButton(
              key: kLockPlayKey,
              icon: refused.contains(route)
                  ? Icons.link_off
                  : _icon(card.button),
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
