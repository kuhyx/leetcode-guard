/// The gate sections of the Status tab: verdict and credits. Solves, days
/// and budgets live in `status_days.dart`, the diagnostic ones in
/// `status_health.dart`.
///
/// Colour is load-bearing, as in the tkinter window it replaces: red means
/// the gate is holding you, amber needs attention, green is clear. Every
/// sentence of rules (pricing, "why it did not trigger") is Python's own
/// text from the snapshot: nothing here re-derives a rule. No words are
/// painted (textgate): those sentences are spoken, and only their dates and
/// numbers are drawn, next to an icon.
library;

import 'package:leetcode_guard/src/format.dart';
import 'package:leetcode_guard/src/model/snapshot.dart';
import 'package:leetcode_guard/src/ui/more_sheet.dart';
import 'package:leetcode_guard/src/ui/status_glyphs.dart';
import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The icon of each gate state Python publishes (`GateState` in
/// `gate.dart`); anything else is a question mark.
IconData gateStateIcon(String? state) => switch (state) {
  'not-started' => Icons.hourglass_empty,
  'already-charged' => Icons.done_all,
  'charged' => Icons.paid,
  'locked' => Icons.lock,
  'locked-clock' => Icons.update_disabled,
  'free-day' => Icons.beach_access,
  'sick-day' => Icons.sick,
  'focus-day' => Icons.center_focus_strong,
  _ => Icons.help_outline,
};

/// "Right now": am I locked, and why.
Widget verdictSection(BuildContext context, StatusData? s) {
  const semantics = 'Right now';
  final leading = sectionIcon(Icons.lock_clock, spoken: semantics);
  if (s == null) {
    return SectionCard.unknown(spoken: semantics, leading: leading);
  }
  final colors = statusColors(context);
  final danger = Theme.of(context).colorScheme.error;
  final reason = s.reason ?? 'Reason $kUnknown';
  final headline = switch (s.locked) {
    true => GlyphLine(
      Icons.lock,
      show(s.needed),
      spoken: 'LOCKED: solve ${show(s.needed)} more. $reason',
      color: danger,
      strong: true,
      glyphs: [Icon(Icons.code, color: danger)],
    ),
    false => GlyphLine(
      Icons.lock_open,
      '',
      spoken: 'Unlocked (${show(s.state)}). $reason',
      color: (s.available ?? 0) > 0 ? colors.success : colors.warning,
      strong: true,
      glyphs: [Icon(gateStateIcon(s.state))],
    ),
    null => GlyphLine(
      Icons.help_outline,
      kUnknown,
      spoken: 'Lock state $kUnknown. $reason',
      strong: true,
    ),
  };
  final explanation = s.explanation;
  return SectionCard(
    spoken: semantics,
    leading: leading,
    children: [
      KeyedSubtree(key: const Key('verdict'), child: headline),
      ...iconPairs([
        InfoRow(show(s.day), spoken: 'Day', icon: Icons.today),
        InfoRow(show(s.cost), spoken: 'Cost', icon: Icons.sell_outlined),
        InfoRow(show(s.surcharge), spoken: 'Surcharge', icon: Icons.add_card),
        InfoRow(show(s.chargedToday), spoken: 'Paid today', icon: Icons.paid),
      ]),
      if (explanation != null && explanation.isNotEmpty)
        showAllButton(
          context,
          label: '',
          icon: Icons.help_outline,
          spoken: semantics,
          rows: [
            for (final (i, line) in explanation.indexed)
              spokenNote(Icons.notes, '${i + 1}. $line'),
          ],
        ),
    ],
  );
}

/// "Credits (tokens)": what you have, earned and spent.
Widget creditsSection(BuildContext context, StatusData? s) {
  const semantics = 'Credits (tokens)';
  final leading = sectionIcon(Icons.toll, spoken: semantics);
  if (s == null) {
    return SectionCard.unknown(spoken: semantics, leading: leading);
  }
  final colors = statusColors(context);
  final debt = s.debt;
  return SectionCard(
    spoken: semantics,
    leading: leading,
    children: [
      GlyphLine(
        Icons.toll,
        show(s.available),
        spoken: '${show(s.available)} available',
        color: (s.available ?? 0) > 0 ? colors.success : colors.warning,
        strong: true,
        key: const Key('available'),
      ),
      ...iconPairs([
        InfoRow(
          show(s.earnedAllTime),
          spoken: 'Earned all-time',
          icon: Icons.add,
        ),
        InfoRow(
          show(s.spentAllTime),
          spoken: 'Spent all-time',
          icon: Icons.remove,
        ),
        InfoRow(
          show(s.needed),
          spoken: 'Needed today',
          icon: Icons.flag_outlined,
        ),
        if (debt == null)
          InfoRow(kUnknown, spoken: 'Debt', icon: Icons.money_off)
        else ...[
          InfoRow(
            show(debt.outstanding),
            spoken: 'Debt outstanding',
            icon: Icons.money_off,
            color: (debt.outstanding ?? 0) > 0 ? colors.warning : null,
          ),
          InfoRow(
            show(debt.owed),
            spoken: 'Debt owed',
            icon: Icons.receipt_long,
          ),
          InfoRow(show(debt.repaid), spoken: 'Debt repaid', icon: Icons.replay),
          InfoRow(
            show(debt.missedDays),
            spoken: 'Missed days',
            icon: Icons.event_busy,
          ),
        ],
      ]),
      if (s.pricingNote case final String note)
        showAllButton(
          context,
          label: '',
          icon: Icons.sell_outlined,
          spoken: semantics,
          rows: [spokenNote(Icons.sell_outlined, note)],
        ),
    ],
  );
}
