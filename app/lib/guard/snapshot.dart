/// The status app's snapshot, schema 1 (`_snapshot.py`).
///
/// For display only: nothing that decides, charges or credits may read it.
/// Unknown is null, never 0.
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/off_days.dart';
import 'package:leetcode_guard/guard/profile.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/snapshot_projection.dart';
import 'package:leetcode_guard/guard/snapshot_status.dart';
import 'package:leetcode_guard/guard/status_full.dart';

/// The shape the app knows how to read.
const schemaVersion = 1;

/// [time] in local time without a fraction.
String _seconds(DateTime time) => isoLocal(
  DateTime.fromMillisecondsSinceEpoch(
    (time.millisecondsSinceEpoch / 1000).floor() * 1000,
  ),
);

String _unix(double seconds) =>
    _seconds(DateTime.fromMicrosecondsSinceEpoch((seconds * 1e6).round()));

/// Solved and total per difficulty, as last mirrored.
Map<String, Object?>? progressSection(Progress? progress) => progress == null
    ? null
    : {
        'solved': progress.solved,
        'total': progress.total,
        'solved_all': progress.solvedAll,
        'total_all': progress.totalAll,
        'fetched_at': _unix(progress.fetchedAt),
      };

/// The Profile tab; streaks count UTC days, as the calendar does.
Map<String, Object?>? profileSection(
  Profile? profile, {
  required DateTime now,
}) {
  if (profile == null) return null;
  final runs = switch (profile.calendar) {
    final calendar? => streaks(calendar, now.toUtc()),
    null => null,
  };
  return {
    'difficulty': {
      for (final name in difficulties)
        name.toLowerCase(): [profile.solved[name], profile.total[name]],
    },
    'streak_current': runs?.current,
    'streak_longest': runs?.longest,
    'calendar': profile.calendar,
    'acceptance_rate': profile.acceptanceRate,
    'fetched_at': _unix(profile.fetchedAt),
  };
}

/// The whole snapshot at [now]; [coach] is the coach's own block.
Map<String, Object?> buildSnapshot(
  FullStatus full, {
  required Progress? progress,
  required Profile? profile,
  required Map<String, Object?>? coach,
  required OffDays off,
  required DateTime now,
}) => {
  'schema': schemaVersion,
  'generated_at': _seconds(now),
  'status': statusSection(full),
  'progress': progressSection(progress),
  'projection_price': currentBase,
  'projections': buildProjections(full.gate, progress, off: off, now: now),
  'profile': profileSection(profile, now: now),
  'coach': coach,
};
