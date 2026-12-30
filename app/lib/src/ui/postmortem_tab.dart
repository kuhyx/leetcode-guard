/// The Post-mortem tab: what the tutor learned from each finished unit.
///
/// No words before a tap (textgate): a bar per unit (post-theory one-shot
/// rate), the selected unit's problem grid and its card-change chips. A tap
/// on a bar, row or chip reveals content: the unit, the problem's finding,
/// the card's front and finding. Display-only, read from the snapshot on
/// the phone and on the desktop alike (DOCS-postmortem.md).
library;

import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/src/model/postmortem.dart';
import 'package:leetcode_guard/src/ui/card_grid.dart';
import 'package:leetcode_guard/src/ui/postmortem_chart.dart';
import 'package:leetcode_guard/src/ui/postmortem_chips.dart';
import 'package:leetcode_guard/src/ui/postmortem_grid.dart';
import 'package:leetcode_guard/src/ui/postmortem_progress.dart';
import 'package:leetcode_guard/src/ui/postmortem_reveal.dart';
import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

// Section titles: spoken only (SectionCard paints the icon).
const _chartSemantics = 'One-shot rate after the theory';
const _gridSemantics = 'Problems';
const _cardsSemantics = 'Card changes';

const _chartIcon = Icon(
  Icons.bar_chart,
  semanticLabel: _chartSemantics,
  key: Key('pm-section-chart'),
);
const _gridIcon = Icon(
  Icons.grid_on,
  semanticLabel: _gridSemantics,
  key: Key('pm-section-grid'),
);
const _cardsIcon = Icon(
  Icons.style_outlined,
  semanticLabel: _cardsSemantics,
  key: Key('pm-section-cards'),
);

/// The tab over the snapshot's `postmortems`.
class PostmortemTab extends StatefulWidget {
  /// Creates the tab; null [units] is unknown, empty is "none yet".
  const new({
    required this.units,
    this.progress,
    this.now = DateTime.now,
    super.key,
  });

  /// Every unit, oldest first.
  final List<PostmortemUnit>? units;

  /// The running (or last) post-mortem; shown on top while it matters.
  final PostmortemProgress? progress;

  /// The clock the progress card counts with.
  final DateTime Function() now;

  @override
  State<PostmortemTab> createState() => _PostmortemTabState();
}

class _PostmortemTabState extends State<PostmortemTab> {
  /// The tapped bar; null shows the newest unit, unnamed.
  int? _unit;
  int? _problem;
  int? _card;

  void _selectUnit(int i) => setState(() {
    _unit = _unit == i ? null : i;
    _problem = _card = null;
  });

  void _toggleProblem(int i) =>
      setState(() => _problem = _problem == i ? null : i);

  void _toggleCard(int i) => setState(() => _card = _card == i ? null : i);

  @override
  Widget build(BuildContext context) {
    final units = widget.units;
    final live = widget.progress;
    final top = [
      if (live != null && showProgress(live, widget.now()))
        PostmortemProgressCard(progress: live, now: widget.now),
    ];
    if (units == null) {
      return CardGrid(
        cards: [
          ...top,
          const SectionCard.unknown(
            spoken: _chartSemantics,
            leading: _chartIcon,
          ),
          const SectionCard.unknown(spoken: _gridSemantics, leading: _gridIcon),
          const SectionCard.unknown(
            spoken: _cardsSemantics,
            leading: _cardsIcon,
          ),
        ],
      );
    }
    if (units.isEmpty) {
      return top.isEmpty ? const _NoneYet() : CardGrid(cards: top);
    }
    final tapped = _unit;
    final index = math.min(tapped ?? units.length - 1, units.length - 1);
    final unit = units[index];
    return CardGrid(
      listKey: const Key('postmortem-list'),
      cards: [
        ...top,
        SectionCard(
          spoken: _chartSemantics,
          leading: _chartIcon,
          children: [
            OneShotBars(units: units, selected: index, onTap: _selectUnit),
            if (tapped != null)
              Reveal(key: const Key('pm-reveal-unit'), title: unit.unit),
          ],
        ),
        SectionCard(
          spoken: _gridSemantics,
          leading: _gridIcon,
          children: problemGrid(
            context,
            unit.problems,
            selected: _problem,
            onTap: _toggleProblem,
          ),
        ),
        SectionCard(
          spoken: _cardsSemantics,
          leading: _cardsIcon,
          children: cardChips(unit.cards, selected: _card, onTap: _toggleCard),
        ),
      ],
    );
  }
}

/// No post-mortem yet: the tab's glyph, large and muted, and no sentence.
class _NoneYet extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Center(
    child: Icon(
      Icons.fact_check_outlined,
      key: const Key('pm-empty'),
      size: AppSpacing.xxl,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      semanticLabel: 'No post-mortem yet',
    ),
  );
}
