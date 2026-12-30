/// The scrolling list of problems.
library;

import 'dart:math';

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/view_data.dart';
import 'package:leetcode_guard/guard/view_types.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/step_list.dart';
import 'package:material_ui/material_ui.dart';

/// How many rows are there before any scrolling.
const firstRows = 16;

/// How many more come each time the end is near.
const moreRows = 8;

/// The part of the list that is scrolled past before more rows come.
const nearEnd = 0.8;

/// A window narrower than this is a phone: its titles need two lines.
const narrowWidth = 600.0;

/// The rows of one monitor, each with its Open button.
class ProblemRows extends StatefulWidget {
  /// The rows of [model].
  const new({
    required this.model,
    required this.theme,
    required this.hooks,
    this.refused = const {},
    super.key,
  });

  /// Links nothing took.
  final Set<String> refused;

  /// What to show.
  final ViewModel model;

  /// The sizes.
  final LockTheme theme;

  /// What the buttons do.
  final ViewHooks hooks;

  @override
  State<ProblemRows> createState() => _ProblemRowsState();
}

class _ProblemRowsState extends State<ProblemRows> {
  final _scroll = ScrollController();
  int _shown = firstRows;

  /// The problem whose steps stand in place of the rows.
  String? _stepsOf;

  /// How many rows tall the list is, and on which kind of screen.
  int _tall = 1;
  int? _limit;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _fit();
  }

  @override
  void didUpdateWidget(ProblemRows old) {
    super.didUpdateWidget(old);
    _fit();
  }

  /// It never gets lower within one screen: a row that a solve took away
  /// leaves its gap, so the buttons do not move.
  void _fit() {
    final limit = widget.model.screen.rows;
    final rows = min(limit, widget.model.problems.length);
    _tall = limit == _limit ? max(_tall, rows) : max(1, rows);
    _limit = limit;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final all = widget.model.problems.length;
    final at = _scroll.position;
    final end = at.pixels + at.viewportDimension;
    final height = at.maxScrollExtent + at.viewportDimension;
    if (_shown >= all || end < height * nearEnd) return;
    setState(() => _shown = min(_shown + moreRows, all));
    // The new rows can hold a problem that was solved by now.
    widget.hooks.onReveal?.call(_shown);
  }

  @override
  Widget build(BuildContext context) {
    final ViewModel(:problems, :screen) = widget.model;
    final theme = widget.theme;
    // Two lines of the title, at whatever size the phone's text is set to.
    final title = theme.subtitle(AppPalette.textOnDark).fontSize!;
    final row = MediaQuery.sizeOf(context).width < narrowWidth
        ? max(
            theme.row,
            2 * MediaQuery.textScalerOf(context).scale(title) * 1.5 +
                2 * theme.xs,
          )
        : theme.row;
    final ticks = widget.hooks.ticks;
    if (ticks != null) {
      // Gone from the list (solved): back to the rows.
      for (final line in problems) {
        if (line.slug.isEmpty || line.slug != _stepsOf) continue;
        return StepList(
          key: ValueKey(line.slug),
          line: line,
          ticks: ticks,
          theme: theme,
          row: row,
          onOpen: widget.hooks.onOpen,
          refused: widget.refused.contains(line.url),
          onBack: () => setState(() => _stepsOf = null),
        );
      }
    }
    return SizedBox(
      height: _tall * row,
      child: problems.isEmpty
          ? Center(
              child: Text(
                '${Glyph.any}  ${Glyph.credit}',
                style: theme.subtitle(AppPalette.mutedOnDark),
              ),
            )
          : Scrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: ListView.builder(
                controller: _scroll,
                itemExtent: row,
                itemCount: min(_shown, problems.length),
                itemBuilder: (context, i) => ProblemRow(
                  key: Key('lock-row-$i'),
                  refused: widget.refused.contains(problems[i].url),
                  line: problems[i],
                  theme: theme,
                  hooks: widget.hooks,
                  rework: screen.rework != null,
                  onSteps: () => setState(() => _stepsOf = problems[i].slug),
                ),
              ),
            ),
    );
  }
}

/// One problem.
class ProblemRow extends StatelessWidget {
  /// [line], with a `?` when [rework].
  const new({
    required this.line,
    required this.theme,
    required this.hooks,
    required this.rework,
    this.refused = false,
    this.onSteps,
    super.key,
  });

  /// Shows its steps.
  final VoidCallback? onSteps;

  /// Whether nothing took its link.
  final bool refused;

  /// What it says.
  final ProblemLine line;

  /// The sizes.
  final LockTheme theme;

  /// What the buttons do.
  final ViewHooks hooks;

  /// Whether the tutor can talk about it.
  final bool rework;

  static Color _colour(String difficulty) => switch (difficulty) {
    'Easy' => AppPalette.success,
    'Medium' => AppPalette.warning,
    'Hard' => AppPalette.danger,
    _ => AppPalette.mutedOnDark,
  };

  @override
  Widget build(BuildContext context) {
    final open = hooks.onOpen;
    final talk = hooks.onRework;
    final asks = rework && line.slug.isNotEmpty && talk != null;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: theme.md, vertical: theme.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              line.label,
              // Two on a phone: one cut two titles down to the same word.
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.subtitle(AppPalette.textOnDark),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: theme.sm),
            child: Text(
              line.mark,
              style: theme.subtitle(_colour(line.difficulty)),
            ),
          ),
          if (hooks.ticks case final ticks? when line.slug.isNotEmpty) ...[
            SignButton(
              icon: ticks.of(line.slug) > 0
                  ? Icons.playlist_add_check
                  : Icons.checklist,
              spoken: 'steps',
              onPressed: onSteps,
            ),
            SizedBox(width: theme.sm),
          ],
          if (open != null)
            GlyphButton(
              icon: refused ? Icons.link_off : Icons.open_in_new,
              tip: 'open',
              onPressed: () => open(line.url),
            ),
          SizedBox(width: theme.sm),
          // Its place stays when it is not there: Open does not move.
          Visibility(
            visible: asks,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: GlyphButton(
              icon: Icons.question_mark,
              tip: 'rework',
              quiet: true,
              onPressed: asks ? () => talk(line.slug) : null,
            ),
          ),
        ],
      ),
    );
  }
}
