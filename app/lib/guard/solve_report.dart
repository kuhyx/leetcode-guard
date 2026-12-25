/// The flagged-solve report: what `--flagged` prints and `get_flagged` returns
/// (`_attempt_report.py`).
///
/// It writes nothing. For display only: nothing that decides may import it.
library;

import 'package:leetcode_guard/guard/attempt_model.dart';
import 'package:leetcode_guard/guard/attempt_store.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solve_times.dart';

String _iso(int stamp) =>
    isoLocal(DateTime.fromMillisecondsSinceEpoch(stamp * 1000));

Map<String, Object?> _row(Solve found) => {
  'slug': found.slug,
  'accepted_at': _iso(found.acceptedAt),
  'active_seconds': found.activeSeconds,
  'span_seconds': found.spanSeconds,
  'tab_seconds': found.tabSeconds,
  'failed': found.failed,
  'first_submission_active_seconds': found.firstSubmissionActiveSeconds,
  'theory': found.theory,
  'flagged': found.flagged,
  'day': dayOf(found.acceptedAt),
};

List<Solve> _newestFirst(Iterable<Solve> solves) =>
    solves.toList()..sort((a, b) {
      final byTime = b.acceptedAt.compareTo(a.acceptedAt);
      return byTime != 0 ? byTime : a.slug.compareTo(b.slug);
    });

/// Measures every solve and puts the report together: the flagged solves of
/// all time kept, the measured and unknown ones of the last [windowDays] days,
/// and the share of measured ones under 10 minutes (null, never 0, with none).
Map<String, Object?> buildReport(
  Iterable<Credit> earned,
  Map<String, AttemptRecord> records, {
  required DateTime now,
  Set<String> cleared = const {},
}) {
  final history = <String, List<AttemptRecord>>{};
  for (final found in records.values) {
    history.putIfAbsent(found.slug, () => []).add(found);
  }
  final solves = [
    for (final credit in firstCredits(earned))
      measure(credit, history[credit.slug] ?? [], cleared: cleared),
  ];
  final floor =
      now.subtract(const Duration(days: windowDays)).microsecondsSinceEpoch /
      1000000;
  final recent = _newestFirst(solves.where((s) => s.acceptedAt >= floor));
  final measured = [...recent.where((s) => s.measured)];
  final fast = measured.where((s) => s.activeSeconds < fastSeconds).length;
  return {
    'generated_at': isoLocal(now),
    'threshold_seconds': flagSeconds,
    'window_days': windowDays,
    'flagged': [
      for (final s in _newestFirst(solves.where((s) => s.flagged))) _row(s),
    ],
    'measured': [for (final s in measured) _row(s)],
    'unknown': [
      for (final s in recent)
        if (!s.measured) {'slug': s.slug, 'accepted_at': _iso(s.acceptedAt)},
    ],
    'under_10_min_share': measured.isEmpty ? null : fast / measured.length,
  };
}

/// The report over the ledger and `attempts.json` in [files].
Map<String, Object?> loadReport(
  GuardFiles files, {
  required HmacKey? key,
  DateTime? now,
  Set<String> cleared = const {},
}) => buildReport(
  creditsOf(Ledger.load(files.ledger, key)),
  AttemptStore.of(files).load(),
  now: now ?? DateTime.now(),
  cleared: cleared,
);
