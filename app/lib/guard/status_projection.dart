/// What `--status --by` shows: the position now and on a typed date
/// (`_status_projection.py`).
///
/// Everything reads files only, except [fetchLiveProgress].
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/off_days.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/projection.dart';
import 'package:leetcode_guard/guard/projection_text.dart';
import 'package:leetcode_guard/guard/scenario.dart';
import 'package:leetcode_guard/guard/scenario_text.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/status_model.dart';

/// The target is behind today.
const pastTarget = 'That date is already behind you -- pick today or later.';

/// The target is no date.
const unreadableTarget = 'Not a date. Use dd.mm.yyyy, e.g. 31.12.2026.';

/// The price is no whole number of credits.
const badPrice = 'Price must be a whole number of credits, $minPrice or more.';

/// A goal was typed with no solved counts to work it from.
const goalNeedsCounts = 'A goal needs the solved counts above.';

/// The three controls' text.
class ProjectionInputs {
  /// The typed entries; a blank goal means none.
  const new({
    required this.targetText,
    this.priceText = '$currentBase',
    this.goalTexts = const {},
  });

  /// End of this year, at the live price, no goal.
  factory standard(Day today) =>
      ProjectionInputs(targetText: formatTarget(defaultTarget(today)));

  /// The date entry, `dd.mm.yyyy`.
  final String targetText;

  /// The Tue-Thu base price entry.
  final String priceText;

  /// Per-difficulty goal entries.
  final Map<String, String> goalTexts;

  static int? _count(String text) =>
      RegExp(r'^\d+$').hasMatch(text) ? int.tryParse(text) : null;

  /// The base price, or null when the entry is not one.
  int? price() => switch (_count(priceText.trim())) {
    final value? when value >= minPrice => value,
    _ => null,
  };

  /// The goal (null when every entry is blank), or the complaint.
  ({Goal? goal, String? problem}) goal() {
    final counts = <String, int>{};
    for (final MapEntry(key: name, value: text) in goalTexts.entries) {
      final cleaned = text.trim();
      if (cleaned.isEmpty) continue;
      if (!difficulties.contains(name)) {
        return (
          goal: null,
          problem:
              "No such difficulty '$name'; use ${difficulties.join(', ')}.",
        );
      }
      final count = _count(cleaned);
      if (count == null) {
        return (
          goal: null,
          problem: 'The $name goal must be a whole number, or blank.',
        );
      }
      counts[name] = count;
    }
    return (goal: counts.isEmpty ? null : Goal(counts), problem: null);
  }
}

/// The position now, then the position on the date.
class ProjectionReport {
  /// [projection] is null with [problem] set when the target could not be used.
  const new(
    this.progress,
    this.projection, {
    this.problem,
    this.baseCost,
    this.scenario,
    this.goal,
    this.goalProblem,
  });

  /// The solved counts, when known.
  final Progress? progress;

  /// The position on the target date.
  final Projection? projection;

  /// Why there is no projection.
  final String? problem;

  /// The price projected at.
  final int? baseCost;

  /// The what-if for the goal.
  final Scenario? scenario;

  /// The goal behind [scenario].
  final Goal? goal;

  /// Why there is no what-if.
  final String? goalProblem;

  /// Solved / total per difficulty, today.
  List<String> nowLines() => progressLines(progress);

  /// The working and the counts on the target date, or why not.
  List<String> thenLines() => switch ((projection, baseCost)) {
    (final projected?, final cost?) => [
      pricesLine(cost),
      ...projectionLines(projected, progress),
    ],
    _ => [problem ?? unreadableTarget],
  };

  /// The what-if for the goal, the complaint, or nothing when none was set.
  List<String> goalLines() {
    if (goalProblem case final complaint?) return [complaint];
    return switch ((scenario, goal, progress)) {
      (final what?, final wanted?, final now?) => scenarioLines(
        what,
        wanted,
        now,
      ),
      _ => const [],
    };
  }
}

/// The four facts the projection needs, off a gate snapshot.
Position positionOf(
  StatusSnapshot snapshot, {
  required OffDays off,
  required DateTime now,
}) => Position(
  today: Day.parse(snapshot.day) ?? Day.local(now),
  chargedToday: snapshot.verdict.chargedToday,
  available: snapshot.balance.available,
  debtOutstanding: snapshot.debt.outstanding,
  isSick: off.standsDown,
);

/// Parses the inputs, projects, and works the goal. Never throws on input.
ProjectionReport buildReport(
  StatusSnapshot snapshot,
  Progress? progress,
  ProjectionInputs inputs, {
  required GuardFiles files,
  required DateTime now,
}) {
  final target = parseTarget(inputs.targetText);
  if (target == null) {
    return ProjectionReport(progress, null, problem: unreadableTarget);
  }
  // Read once: a far target asks about hundreds of thousands of days.
  final off = OffDays.read(files);
  final position = positionOf(snapshot, off: off, now: now);
  if (target < position.today) {
    return ProjectionReport(progress, null, problem: pastTarget);
  }
  final price = inputs.price();
  if (price == null) {
    return ProjectionReport(progress, null, problem: badPrice);
  }
  final projection = project(
    target,
    position,
    isFree: off.isFree,
    progress: progress,
    costOf: (day) => dayCost(day, base: price),
  );
  final (:goal, problem: complaint) = inputs.goal();
  if (complaint != null || goal == null || progress == null) {
    return ProjectionReport(
      progress,
      projection,
      baseCost: price,
      goalProblem: complaint ?? (goal == null ? null : goalNeedsCounts),
    );
  }
  return ProjectionReport(
    progress,
    projection,
    baseCost: price,
    goal: goal,
    scenario: buildScenario(
      price,
      goal,
      progress,
      projection,
      // Free or sick: either way the day collects nothing.
      isFree: (day) => off.isFree(day) || off.standsDown(day),
    ),
  );
}

/// Whatever the last fetch mirrored, or null. Reads one file.
Progress? cachedProgress(GuardFiles files) =>
    readProgressCache(files.data('progress_cache.json'));

/// Refreshes the mirror, falling back to it on failure.
Future<Progress?> fetchLiveProgress(
  GuardFiles files, {
  required DateTime now,
  Asker Function(GuardFiles files) open = openLeetCode,
}) async {
  final asker = open(files);
  final progress = await refreshProgress(
    asker.post,
    asker.username,
    files.data('progress_cache.json'),
    now: now.millisecondsSinceEpoch / 1000,
  );
  if (progress == null) {
    guardLog('no solve progress available, live or cached');
  }
  return progress;
}
