/// How long one solve really took, from heartbeats and the ledger's credit
/// (`_attempts.py`).
///
/// A solve is the earliest credit of a slug. Active time sums the gaps between
/// neighbouring beats, closed by the accept time, of at most [gapSeconds]. For
/// display only: nothing that decides may import this library.
library;

import 'package:leetcode_guard/guard/attempt_model.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';

/// Active time above this, with the theory taught, flags the solve.
const int flagSeconds = 20 * 60;

/// Active time below this counts as a fast solve in the share.
const int fastSeconds = 10 * 60;

/// A longer gap between beats means the problem was not on screen.
const int gapSeconds = 5 * 60;

/// How far back the report's measured list and share look.
const int windowDays = 28;

/// One accepted submission as the ledger recorded it, at unix seconds.
typedef Credit = ({String slug, int acceptedAt});

/// The measurement of one solve.
typedef Solve = ({
  String slug,
  int acceptedAt,
  bool measured,
  int activeSeconds,
  int? spanSeconds,
  Map<String, int> tabSeconds,
  Map<String, int> failed,
  int firstSubmissionActiveSeconds,
  String theory,
  bool flagged,
});

final RegExp _digits = RegExp(r'^\d+$');

/// The credit rows that name a slug and carry a numeric `submitted_at`.
List<Credit> creditsOf(Ledger ledger) {
  final found = <Credit>[];
  for (final entry in ledger.ofKind(Kind.credit)) {
    final slug = entry.detail['title_slug'] ?? '';
    final stamp = entry.detail['submitted_at'] ?? '';
    final at = _digits.hasMatch(stamp) ? int.tryParse(stamp) : null;
    if (slug.isNotEmpty && at != null) {
      found.add((slug: slug, acceptedAt: at));
    }
  }
  return found;
}

/// One credit per slug, the earliest.
List<Credit> firstCredits(Iterable<Credit> earned) {
  final earliest = <String, Credit>{};
  for (final credit in earned) {
    final known = earliest[credit.slug];
    if (known == null || credit.acceptedAt < known.acceptedAt) {
      earliest[credit.slug] = credit;
    }
  }
  return [...earliest.values];
}

/// The gaps of at most [gapSeconds] between [beats] closed by [end], summed.
int activeSeconds(Iterable<int> beats, int end) {
  final times = [...beats.toList()..sort(), end];
  var total = 0;
  for (var i = 1; i < times.length; i++) {
    final gap = times[i] - times[i - 1];
    if (gap <= gapSeconds) total += gap;
  }
  return total;
}

/// Each counted gap goes to the tab of the beat that starts it.
Map<String, int> _tabSeconds(List<Beat> beats, int end) {
  final tabs = {for (final tab in attemptTabs) tab: 0};
  // `List.sort` is not stable and two beats may share a second.
  final ordered = beats.indexed.toList()
    ..sort((a, b) {
      final byTime = a.$2.at.compareTo(b.$2.at);
      return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
    });
  for (final (i, (_, beat)) in ordered.indexed) {
    final later = i + 1 < ordered.length ? ordered[i + 1].$2.at : end;
    final spent = tabs[beat.tab];
    if (later - beat.at <= gapSeconds && spent != null) {
      tabs[beat.tab] = spent + later - beat.at;
    }
  }
  return tabs;
}

/// The accept time minus the first beat on its own day, or null without one.
int? _spanSeconds(List<AttemptRecord> history, String day, int end) {
  int? first;
  for (final found in history) {
    if (found.day != day) continue;
    for (final beat in found.beats) {
      if (beat.at <= end && (first == null || beat.at < first)) {
        first = beat.at;
      }
    }
  }
  return first == null ? null : end - first;
}

/// Failed submissions by status, in the statuses' order.
Map<String, int> _failures(List<AttemptSubmission> subs) {
  final counts = <String, int>{};
  for (final sub in subs) {
    if (sub.status != 'Accepted') {
      counts[sub.status] = (counts[sub.status] ?? 0) + 1;
    }
  }
  return {
    for (final status in counts.keys.toList()..sort()) status: counts[status]!,
  };
}

/// Measures one solve from [history], every day record of its slug.
///
/// A slug in [cleared] was reviewed and is never flagged. Without a beat before
/// the accept time the solve is not measured.
Solve measure(
  Credit credit,
  List<AttemptRecord> history, {
  Set<String> cleared = const {},
}) {
  final end = credit.acceptedAt;
  final day = dayOf(end);
  final beats = [
    for (final found in history)
      for (final beat in found.beats)
        if (beat.at <= end) beat,
  ];
  final subs = [
    for (final found in history)
      for (final sub in found.submissions.values)
        if (sub.at <= end) sub,
  ];
  final cut =
      subs.fold<int?>(
        null,
        (low, sub) => low == null || sub.at < low ? sub.at : low,
      ) ??
      end;
  String? taught;
  for (final found in history) {
    if (found.day == day) {
      taught = found.theoryAtSolve;
      break;
    }
  }
  final theory = taught == null || taught.isEmpty ? 'unknown' : taught;
  final active = activeSeconds(beats.map((beat) => beat.at), end);
  return (
    slug: credit.slug,
    acceptedAt: end,
    measured: beats.isNotEmpty,
    activeSeconds: active,
    spanSeconds: _spanSeconds(history, day, end),
    tabSeconds: _tabSeconds(beats, end),
    failed: _failures(subs),
    firstSubmissionActiveSeconds: activeSeconds(
      beats.map((beat) => beat.at).where((at) => at <= cut),
      cut,
    ),
    theory: theory,
    flagged:
        beats.isNotEmpty &&
        active > flagSeconds &&
        theory == 'done' &&
        !cleared.contains(credit.slug),
  );
}
