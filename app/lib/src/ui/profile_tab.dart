/// The Profile tab: difficulty split, streaks, acceptance rate and the
/// 52-week submission heatmap.
///
/// No words (textgate, 2026-11-08): every section paints its icon, the
/// titles and row labels are spoken only.
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/src/format.dart';
import 'package:leetcode_guard/src/model/snapshot.dart';
import 'package:leetcode_guard/src/ui/card_grid.dart';
import 'package:leetcode_guard/src/ui/difficulty_mark.dart';
import 'package:leetcode_guard/src/ui/heatmap.dart';
import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

// Section titles: spoken only. SectionCard speaks its title and paints
// `leading`; the phone's section chip shows the icon, which speaks it too.
const _splitSemantics = 'Difficulty split';
const _streaksSemantics = 'Streaks';
const _acceptanceSemantics = 'Acceptance rate';
const _calendarSemantics = 'Submission calendar';

const _splitIcon = Icon(
  Icons.pie_chart_outline,
  semanticLabel: _splitSemantics,
  key: Key('section-difficulty-split'),
);
const _streaksIcon = Icon(
  Icons.local_fire_department,
  semanticLabel: _streaksSemantics,
  key: Key('profile-section-streaks'),
);
const _acceptanceIcon = Icon(
  Icons.percent,
  semanticLabel: _acceptanceSemantics,
  key: Key('section-acceptance-rate'),
);
const _calendarIcon = Icon(
  Icons.calendar_month,
  semanticLabel: _calendarSemantics,
  key: Key('section-submission-calendar'),
);

/// The LeetCode profile view.
class ProfileTab extends StatelessWidget {
  /// Creates the tab over [profile]; [today] ends the heatmap window.
  const new({
    required this.profile,
    required this.today,
    required this.now,
    this.totalsKnown = true,
    super.key,
  });

  /// The profile section, or null when unknown.
  final ProfileData? profile;

  /// The current time, to date a profile mirror that is not from today.
  final DateTime now;

  /// The UTC day the heatmap ends on.
  final DateTime today;

  /// False where nothing knows LeetCode's totals (the browser version): the
  /// solved counts then stand alone and the acceptance rate is left out.
  final bool totalsKnown;

  String _solved(int? solved, int? total) =>
      totalsKnown ? fraction(solved, total) : show(solved);

  /// Profile keys by the [kLevels] key they paint as.
  static const _levels = {'Easy': 'easy', 'Medium': 'medium', 'Hard': 'hard'};

  @override
  Widget build(BuildContext context) {
    final p = profile;
    if (p == null) {
      return const CardGrid(
        cards: [
          SectionCard.unknown(spoken: _splitSemantics, leading: _splitIcon),
          SectionCard.unknown(spoken: _streaksSemantics, leading: _streaksIcon),
          SectionCard.unknown(
            spoken: _acceptanceSemantics,
            leading: _acceptanceIcon,
          ),
        ],
        footer: [
          SectionCard.unknown(
            spoken: _calendarSemantics,
            leading: _calendarIcon,
          ),
        ],
      );
    }
    final calendar = p.calendar;
    return CardGrid(
      // The PC serves a dated mirror when a refresh fails, so say how old.
      header: [_FetchedAt(asOfDated(p.fetchedAt, now))],
      cards: [
        SectionCard(
          spoken: _splitSemantics,
          leading: _splitIcon,
          children: [
            for (final MapEntry(:key, :value) in _levels.entries)
              LevelRow(
                key,
                _solved(
                  p.difficulty?[value]?.solved,
                  p.difficulty?[value]?.total,
                ),
              ),
          ],
        ),
        SectionCard(
          spoken: _streaksSemantics,
          leading: _streaksIcon,
          children: [
            InfoRow(
              show(p.streakCurrent),
              spoken: 'Current streak in days',
              icon: Icons.local_fire_department_outlined,
            ),
            InfoRow(
              show(p.streakLongest),
              spoken: 'Longest streak in days',
              icon: Icons.emoji_events_outlined,
            ),
          ],
        ),
        if (totalsKnown)
          SectionCard(
            spoken: _acceptanceSemantics,
            leading: _acceptanceIcon,
            children: [
              InfoRow(
                percent(p.acceptanceRate),
                spoken: 'Accepted',
                icon: Icons.check_circle_outline,
              ),
            ],
          ),
      ],
      // The heatmap is 52 weeks wide: it gets the whole row, not a column.
      footer: [
        if (calendar == null)
          const SectionCard.unknown(
            spoken: _calendarSemantics,
            leading: _calendarIcon,
          )
        else
          SectionCard(
            spoken: _calendarSemantics,
            leading: _calendarIcon,
            children: [
              Heatmap(counts: calendar, today: today),
              InfoRow(
                '${Heatmap.total(calendar, today)}',
                spoken: 'Submissions in the last 52 weeks',
                icon: Icons.functions,
              ),
            ],
          ),
      ],
    );
  }
}

/// When the profile was read: the person glyph tells it apart from the app
/// bar's snapshot time.
class _FetchedAt extends StatelessWidget {
  const new(this.at);

  final String at;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      key: const Key('profile-fetched-at'),
      children: [
        Icon(
          Icons.person_outline,
          color: muted,
          size: AppSpacing.lg,
          semanticLabel: 'Profile read at',
        ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(child: Muted(at)),
      ],
    );
  }
}
