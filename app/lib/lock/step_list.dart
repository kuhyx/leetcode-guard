/// The steps of one problem, in place of the rows: digits are minutes.
library;

import 'dart:math';

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/guard/solve_steps.dart';
import 'package:leetcode_guard/guard/view_data.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:material_ui/material_ui.dart';

/// How many step rows are on screen before any scrolling.
const stepRows = 6;

/// A button that says what it is aloud only: no tooltip, so nothing new is
/// ever painted.
class SignButton extends StatelessWidget {
  /// Shows [icon], spoken as [spoken].
  const new({
    required this.icon,
    required this.spoken,
    required this.onPressed,
    super.key,
  });

  /// The sign.
  final IconData icon;

  /// What it is.
  final String spoken;

  /// What a press does.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    child: Icon(icon, semanticLabel: spoken),
  );
}

/// The kept steps of [line]; only the next one can be ticked, and only the
/// last tick taken back.
class StepList extends StatefulWidget {
  /// Shows the steps of [line].
  const new({
    required this.line,
    required this.ticks,
    required this.theme,
    required this.row,
    required this.onBack,
    this.onOpen,
    this.refused = false,
    super.key,
  });

  /// The problem.
  final ProblemLine line;

  /// What is kept.
  final StepTicks ticks;

  /// The sizes.
  final LockTheme theme;

  /// The height of one row.
  final double row;

  /// Goes back to the problems.
  final VoidCallback onBack;

  /// Opens the problem; null shows no button.
  final void Function(String url)? onOpen;

  /// Whether nothing took its link.
  final bool refused;

  @override
  State<StepList> createState() => _StepListState();
}

class _StepListState extends State<StepList> {
  /// It opens at the last tick, so that the next step is in sight.
  late final _scroll = ScrollController(
    initialScrollOffset: max(0, _done - 1) * widget.row,
  );

  int get _done => widget.ticks.of(widget.line.slug);

  void _keep(int done) =>
      setState(() => widget.ticks.keep(widget.line.slug, done));

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _step(int i, SolveStep step, int done) {
    final theme = widget.theme;
    final ticked = i < done;
    final colour = ticked ? lockColors.onSurfaceVariant : lockColors.onSurface;
    final turn = i == done
        ? () => _keep(done + 1)
        : i == done - 1
        ? () => _keep(i)
        : null;
    return Semantics(
      checked: ticked,
      label: '${step.title}, at most ${step.minutes} minutes. $stepStopRule',
      onTap: turn,
      excludeSemantics: true,
      child: AppTap(
        key: Key('step-$i'),
        onTap: turn,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: theme.md),
          child: Row(
            spacing: theme.sm,
            children: [
              Icon(
                ticked ? Icons.check_box : Icons.check_box_outline_blank,
                color: i == done ? lockColors.primary : colour,
              ),
              Expanded(
                child: Text(
                  step.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.subtitle(colour),
                ),
              ),
              Text('${step.minutes}', style: theme.subtitle(colour)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final StepList(:line, :theme, :row, :onOpen) = widget;
    final done = _done;
    final steps = solveSteps(line.difficulty, done: done);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: theme.md),
          child: Row(
            spacing: theme.sm,
            children: [
              SignButton(
                icon: Icons.arrow_back,
                spoken: 'back',
                onPressed: widget.onBack,
              ),
              Expanded(
                child: Text(
                  line.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.subtitle(lockColors.onSurface),
                ),
              ),
              SignButton(
                icon: Icons.restart_alt,
                spoken: 'start over',
                onPressed: () => _keep(0),
              ),
              if (onOpen != null)
                GlyphButton(
                  icon: widget.refused ? Icons.link_off : Icons.open_in_new,
                  tip: 'open',
                  onPressed: () => onOpen(line.url),
                ),
            ],
          ),
        ),
        SizedBox(
          height: stepRows * row,
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: true,
            child: ListView.builder(
              controller: _scroll,
              itemExtent: row,
              itemCount: steps.length,
              itemBuilder: (context, i) => _step(i, steps[i], done),
            ),
          ),
        ),
      ],
    );
  }
}
