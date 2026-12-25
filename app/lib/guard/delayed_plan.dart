/// Which delayed checks are offered now, which twins are held, and which were
/// solved (`_delayed_plan.py`). Only changes what is shown.
library;

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/delayed_gate.dart';
import 'package:leetcode_guard/guard/delayed_seen.dart';
import 'package:leetcode_guard/guard/delayed_view.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/twins.dart';

/// How long a `hold` twin stays hidden after its `keep` was accepted.
const int holdSeconds = 7 * 24 * 3600;

/// A delayed check visible now; `kind` is `requeue` or `twin`.
typedef Offer = ({String slug, String kind, String unit, double offeredAt});

/// An offered check that has since been solved.
typedef Solve = ({
  String slug,
  String kind,
  String unit,
  double offeredAt,
  String submissionId,
  double solvedAt,
});

/// The files the plan is made from.
typedef DelayedPaths = ({
  String checks,
  String curriculum,
  String tutor,
  String seen,
});

/// The offers, the held twins and the solves to record.
class DelayedPlan {
  /// A plan; empty by default.
  const new({
    this.offers = const [],
    this.held = const {},
    this.solves = const [],
    this.unrecorded = const [],
  });

  /// The checks visible now.
  final List<Offer> offers;

  /// The twins still hidden.
  final Set<String> held;

  /// The checks solved and not yet recorded as solved.
  final List<Solve> solves;

  /// The offers not yet in the record.
  final List<Offer> unrecorded;

  /// The slug and offer time of each offer.
  List<(String, double)> get delayed => [
    for (final offer in offers) (offer.slug, offer.offeredAt),
  ];

  /// The offered slugs that were solved before and must be added again.
  List<String> get requeued => [
    for (final offer in offers)
      if (offer.kind == 'requeue') offer.slug,
  ];
}

typedef _Candidate = ({String slug, String kind, String unit, double? at});

(List<_Candidate>, Set<String>) _candidates(
  DelayedChecks? checks,
  double? gateAt,
  Iterable<Twin> twins,
  Map<String, List<Credit>> credits,
  double now,
) {
  final found = <_Candidate>[
    if (checks != null)
      for (final slug in checks.slugs)
        (slug: slug, kind: 'requeue', unit: checks.unit, at: gateAt),
  ];
  final held = <String>{};
  for (final twin in twins) {
    final earned = credits[twin.keep];
    final due = earned == null || earned.isEmpty
        ? null
        : earned.first.at + holdSeconds;
    if (due == null || now < due) {
      held.add(twin.hold);
    } else {
      found.add((slug: twin.hold, kind: 'twin', unit: twin.module, at: due));
    }
  }
  return (found, held);
}

/// The plan at [now], in unix seconds.
///
/// [gateAt] is when the gate of [checks] opened, null while closed. [credits]
/// are the signed ones, earliest first; [seen] is the harvest's record;
/// [solved] every slug known solved.
DelayedPlan planDelayed({
  required DelayedChecks? checks,
  required double? gateAt,
  required Iterable<Twin> twins,
  required Map<String, List<Credit>> credits,
  required Map<String, Seen> seen,
  required Set<String> solved,
  required double now,
}) {
  final (candidates, held) = _candidates(checks, gateAt, twins, credits, now);
  final offers = <Offer>[];
  final solves = <Solve>[];
  final unrecorded = <Offer>[];
  for (final (:slug, :kind, :unit, :at) in candidates) {
    final record = seen[slug];
    final offeredAt = record?.offeredAt ?? at;
    if (offeredAt == null) continue;
    if (record?.solvedAt != null) {
      held.remove(slug);
      continue;
    }
    final done = credits[slug]
        ?.where((credit) => credit.at >= offeredAt)
        .firstOrNull;
    if (done != null) {
      solves.add((
        slug: slug,
        kind: kind,
        unit: unit,
        offeredAt: offeredAt,
        submissionId: done.id,
        solvedAt: done.at,
      ));
      held.remove(slug);
      continue;
    }
    // A twin solved before it was ever due has nothing left to check.
    if (kind == 'twin' && solved.contains(slug)) {
      held.remove(slug);
      continue;
    }
    final offer = (slug: slug, kind: kind, unit: unit, offeredAt: offeredAt);
    offers.add(offer);
    held.remove(slug);
    if (record == null) unrecorded.add(offer);
  }
  return DelayedPlan(
    offers: offers,
    held: held,
    solves: solves,
    unrecorded: unrecorded,
  );
}

/// The plan from the files at [paths]; an empty one, with a line in the log,
/// when anything fails.
DelayedPlan readPlan(
  Ledger ledger,
  Set<String> solved, {
  required double now,
  required DelayedPaths paths,
}) {
  try {
    final checks = DelayedChecks.load(paths.checks);
    final curriculum = Curriculum.load(paths.curriculum);
    final subjects = [
      for (final unit in curriculum?.units ?? const <Unit>[])
        if (unit.subject.isNotEmpty) unit.subject,
      if (checks != null) checks.subject,
    ];
    return planDelayed(
      checks: checks,
      gateAt: checks == null ? null : gateOpenedAt(checks, paths.tutor),
      twins: readTwins(subjects, paths.tutor),
      credits: ledgerCredits(ledger),
      seen: readSeen(paths.seen),
      solved: solved,
      now: now,
    );
  } on Object catch (error) {
    guardLog('delayed checks unavailable, offering none: ${error.runtimeType}');
    return const DelayedPlan();
  }
}
