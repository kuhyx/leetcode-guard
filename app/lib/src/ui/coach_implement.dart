/// Step 4: the problem link and the Accepted watch. Never graded or forced:
/// it passes only when the relay sees an Accepted (`DOCS-coach-relay.md` §3).
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/src/format.dart';
import 'package:leetcode_guard/src/model/coach_state.dart';
import 'package:leetcode_guard/src/problem_url.dart';
import 'package:leetcode_guard/src/ui/status_health.dart';
import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Spoken only: what the watch glyph says.
const kAcceptedSemantics = 'Accepted on LeetCode.';

/// Spoken only: the last check did not get through.
const kCheckFailedSemantics =
    'Could not check LeetCode just now; the PC tries again within a minute.';

/// Spoken only: no Accepted seen yet.
const kWaitingSemantics =
    'Waiting for Accepted: the PC checks LeetCode once a minute.';

/// Step 4: open the problem, then wait for LeetCode's Accepted.
class ImplementStatus extends StatelessWidget {
  /// Creates the step-4 view.
  const new({
    required this.step,
    required this.url,
    required this.openUrl,
    required this.now,
    super.key,
  });

  /// The clock's now, for the last-checked time.
  final DateTime now;

  /// The relay's view of step 4.
  final CoachStep step;

  /// The problem page, from the session.
  final String? url;

  /// Opens it.
  final UrlOpener openUrl;

  @override
  Widget build(BuildContext context) {
    final target = url;
    final valid = target != null && isProblemUrl(target);
    final checked = step.probedAt;
    // Status hues are fills, not text colours: they mark the icon only.
    final colors = statusColors(context);
    final (semantics, icon, color) = switch ((step.status, step.probe)) {
      (StepStatus.passed, _) => (
        kAcceptedSemantics,
        Icons.check_circle,
        colors.success,
      ),
      (_, 'unknown') => (
        kCheckFailedSemantics,
        Icons.help_outline,
        colors.warning,
      ),
      _ => (
        kWaitingSemantics,
        Icons.hourglass_empty,
        Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    };
    // The watch is a glyph in its hue (the sentence is spoken), then the
    // clock of the last check.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilledButton(
          key: const Key('open-leetcode'),
          onPressed: valid ? () => openUrl(Uri.parse(target)) : null,
          child: const Icon(
            Icons.open_in_new,
            semanticLabel: 'Open on LeetCode',
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Icon(icon, color: color, size: 32, semanticLabel: semantics),
            if (checked != null) ...[
              const SizedBox(width: AppSpacing.md),
              Muted(
                '$kAsOf ${timeOfMs(checked, now)}',
                key: const Key('checked'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
