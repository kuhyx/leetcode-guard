/// The PC lock on the phone: while today is unpaid, the Status tab opens on
/// the unit the lock is on, the tutor cards left in it, a play button and the
/// rows the lock offers. Play goes to the tutor while it has something to ask
/// (lesson, review, flagged card), else to the first problem, in this app.
/// Nothing here holds the phone: only the PC is ever locked.
///
/// No words (textgate): the unit name and problem titles are content; the
/// rest is a lock, the difficulty diamonds, the review `↻` and a count.
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/src/data/external_launch.dart';
import 'package:leetcode_guard/src/format.dart';
import 'package:leetcode_guard/src/model/snapshot.dart';
import 'package:leetcode_guard/src/problem_url.dart';
import 'package:leetcode_guard/src/ui/coach_grade.dart';
import 'package:leetcode_guard/src/ui/difficulty_mark.dart';
import 'package:leetcode_guard/src/ui/status_suggestions.dart';
import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The most of the window the block may take; past it the rows scroll, so
/// the phone's sections (the block sits above their chips) keep their room.
const kLockMaxHeightShare = 0.4;

/// Key of the play button: the next thing to do.
const kLockPlayKey = Key('lock-play');

/// The unit and rows of the lock, on a card like the sections below it.
class StatusLockBlock extends StatelessWidget {
  /// Creates the block over [lock]; [openUrl] opens every row.
  const new({required this.lock, required this.openUrl, this.cards, super.key});

  /// The unit's card counts, shown while it is being learnt.
  final LockCards? cards;

  /// The lock section on screen.
  final LockData lock;

  /// Hands a row's link to the OS.
  final UrlOpener openUrl;

  /// The block for [s], or none while today is paid, unknown or the
  /// snapshot predates the lock section.
  static List<Widget> header(StatusData? s, UrlOpener openUrl) => [
    if (s?.lock case final LockData lock when lock.unpaid ?? false)
      StatusLockBlock(lock: lock, cards: s?.cards, openUrl: openUrl),
  ];

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * kLockMaxHeightShare,
      ),
      child: AppCard(
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.lock,
                    color: statusColors(context).danger,
                    semanticLabel: 'Locked',
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      lock.unit ?? '',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              _PlayPanel(lock: lock, cards: cards, openUrl: openUrl),
              for (final (i, row) in (lock.rows ?? const <LockRow>[]).indexed)
                _LockRowTile(
                  key: Key('lock-row-$i'),
                  row: row,
                  openUrl: openUrl,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A link no app took (no LeetCode app and no browser on a focus-locked
/// phone): the tap must show it failed, never do nothing.
mixin _OpensLinks<T extends StatefulWidget> on State<T> {
  bool failed = false;

  Future<void> open(UrlOpener openUrl, Uri target) async {
    final ok = await openUrl(target);
    if (mounted && ok == failed) setState(() => failed = !ok);
  }
}

Widget _failedMark(BuildContext context) => Icon(
  Icons.link_off,
  size: 20,
  color: statusColors(context).danger,
  semanticLabel: 'Unavailable',
);

/// The desktop lock's theory card: how many cards are left, what a credit
/// costs, and one button for what to do next.
class _PlayPanel extends StatefulWidget {
  const new({required this.lock, required this.cards, required this.openUrl});

  final LockData lock;
  final LockCards? cards;
  final UrlOpener openUrl;

  @override
  State<_PlayPanel> createState() => _PlayPanelState();
}

class _PlayPanelState extends State<_PlayPanel> with _OpensLinks {
  bool get _theory => widget.lock.phase == 'theory';

  /// The tutor while it has something for this unit, else the first problem.
  /// A lesson the tutor cannot open from here (no cards yet: `/plan/`) has no
  /// target at all, rather than skipping ahead to the problems.
  Uri? get _target {
    if (_theory) return tutorUri(widget.lock.learnRoute);
    final row = widget.lock.rows?.firstOrNull;
    return switch (row) {
      LockReview(:final route) => tutorUri(route),
      LockProblem(:final url?) when isProblemUrl(url) => Uri.parse(url),
      _ => null,
    };
  }

  IconData get _icon => switch (_target) {
    null => Icons.block,
    Uri(scheme: 'kuhytutor', host: 'review') => Icons.refresh,
    Uri(scheme: 'kuhytutor', host: 'edit') => Icons.flag,
    _ => Icons.play_arrow,
  };

  List<Widget> _counts(BuildContext context, LockCards cards) {
    final color = Theme.of(context).colorScheme.onSurface;
    final taught = cards.taught;
    final total = cards.total;
    return [
      LinearProgressIndicator(
        value: taught == null || total == null || total <= 0
            ? 0
            : (taught / total).clamp(0, 1),
      ),
      const SizedBox(height: AppSpacing.sm),
      Wrap(
        spacing: AppSpacing.md,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          GlyphCount(
            Icons.style,
            '${show(taught)} / ${show(total)}',
            semanticLabel: 'Cards taught',
            color: color,
          ),
          if ((cards.unreviewed ?? 0) > 0)
            GlyphCount(
              Icons.refresh,
              show(cards.unreviewed),
              semanticLabel: 'Cards to review',
              color: color,
            ),
          if ((cards.flagged ?? 0) > 0)
            GlyphCount(
              Icons.flag,
              show(cards.flagged),
              semanticLabel: 'Cards flagged',
              color: color,
            ),
          GlyphCount(
            Icons.timer_outlined,
            show(cards.minutesPerCredit),
            semanticLabel: 'Tutor minutes for one credit',
            color: color,
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.sm),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.cards case final cards? when _theory)
            ..._counts(context, cards),
          FilledButton(
            key: kLockPlayKey,
            onPressed: target == null
                ? null
                : () => open(widget.openUrl, target),
            child: failed
                ? _failedMark(context)
                : Icon(_icon, size: 32, semanticLabel: 'Start'),
          ),
        ],
      ),
    );
  }
}

class _LockRowTile extends StatefulWidget {
  const new({required this.row, required this.openUrl, super.key});

  final LockRow row;
  final UrlOpener openUrl;

  @override
  State<_LockRowTile> createState() => _LockRowTileState();
}

class _LockRowTileState extends State<_LockRowTile> with _OpensLinks {
  LockRow get row => widget.row;

  /// Where a tap goes: only a LeetCode problem page or a tutor route.
  Uri? get _target => switch (row) {
    LockProblem(:final url?) when isProblemUrl(url) => Uri.parse(url),
    LockProblem() => null,
    LockReview(:final route) => tutorUri(route),
  };

  @override
  Widget build(BuildContext context) {
    final target = _target;
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: target == null ? null : () => open(widget.openUrl, target),
      title: Row(
        children: [
          ...switch (row) {
            LockProblem(:final title, :final difficulty) => [
              SizedBox(
                width: AppSpacing.md * 4,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: DifficultyMark(difficulty ?? ''),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  show(title),
                  style: TextStyle(
                    color: target == null ? null : scheme.primary,
                  ),
                ),
              ),
            ],
            LockReview(:final count) => [
              GlyphCount(
                Icons.refresh,
                show(count),
                semanticLabel: 'Cards due',
                color: scheme.primary,
              ),
              const Spacer(),
            ],
          },
          if (target != null && failed)
            _failedMark(context)
          else if (target != null)
            Icon(Icons.open_in_new, size: 20, color: muted),
        ],
      ),
    );
  }
}
