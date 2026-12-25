/// The one-minute harvester's display-only `attempts:` line
/// (`_attempt_line.py`).
///
/// It writes `attempts.json` only, never the ledger: the theory state of each
/// recent solve, once, and the failed submissions while a tab is watched. No
/// fresh beat means no network call.
library;

import 'package:leetcode_guard/guard/attempt_model.dart';
import 'package:leetcode_guard/guard/attempt_store.dart';
import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/theory.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

/// A beat younger than this means a problem tab was watched just now.
const freshBeatSeconds = 120;

/// How far back a solve may be and still get its snapshot.
const int solveWindowSeconds = 2 * 86400;

const String _creditPrefix = 'ac:';
final RegExp _asciiDigits = RegExp(r'^[0-9]+$');

/// The recent submissions of every status; null means "could not check".
typedef FetchRecent = Future<List<SubmissionRow>?> Function();

/// The earliest solve of each slug, kept when not older than [since].
List<SubmissionRow> _recentSolves(Ledger ledger, double since) {
  final earliest = <String, SubmissionRow>{};
  for (final entry in ledger.ofKind(Kind.credit)) {
    final slug = entry.detail['title_slug'] ?? '';
    final raw = entry.detail['submitted_at'] ?? '';
    final at = _asciiDigits.hasMatch(raw) ? int.tryParse(raw) : null;
    if (!entry.id.startsWith(_creditPrefix) || slug.isEmpty || at == null) {
      continue;
    }
    final best = earliest[slug];
    if (best == null || at < best.at) {
      earliest[slug] = (
        id: entry.id.substring(_creditPrefix.length),
        slug: slug,
        status: 'Accepted',
        at: at,
      );
    }
  }
  return [...earliest.values.where((solve) => solve.at >= since)];
}

/// Slug to the theory state of its unit now; `unknown` when it has none.
String Function(String slug) _theoryResolver(
  GuardFiles files,
  HmacKey? key,
  Curriculum? curriculum,
) {
  final pool = ProblemPool.load(files.pool, key);
  final problems = {
    for (final problem in pool?.problems ?? const <Problem>[])
      problem.slug: problem,
  };
  Blocks? blocks;
  if (curriculum != null) {
    final cards = TutorCards(TutorFiles(files.tutor, key));
    blocks = Blocks(curriculum, cards.theory(curriculum));
  }
  return (slug) {
    final problem = problems[slug];
    if (blocks == null || problem == null) return Theory.unknown.name;
    return blocks.theoryOf(problem.topics).name;
  };
}

String _count(int number, String noun) =>
    '$number $noun${number == 1 ? '' : 's'}';

/// Fetches and merges every status while a tab is watched; null = no fetch.
Future<String?> _mergeFailures(
  AttemptStore store,
  Map<String, AttemptRecord> records,
  DateTime now,
  FetchRecent fetch,
) async {
  int? newest;
  for (final found in records.values) {
    for (final beat in found.beats) {
      if (newest == null || beat.at > newest) newest = beat.at;
    }
  }
  final seconds = now.microsecondsSinceEpoch / 1000000;
  if (newest == null || seconds - newest >= freshBeatSeconds) return null;
  final rows = await fetch();
  if (rows == null) {
    guardLog('recent submissions could not be checked; nothing merged');
    return 'could not check';
  }
  return _count(await store.mergeSubmissions(rows, now: now), 'submission');
}

/// Runs both jobs and says what happened, for the journal: `idle`, or a list
/// such as `2 submissions, 1 snapshot` or `could not check`.
///
/// The records are the ones read before the fetch, as in Python: the fetched
/// submissions do not add a solve to snapshot. A null [curriculum] makes every
/// theory state `unknown`.
Future<String> attemptsLine(
  GuardFiles files, {
  required HmacKey? key,
  required DateTime now,
  required FetchRecent fetch,
  required Curriculum? curriculum,
}) async {
  final store = AttemptStore.of(files);
  final records = store.load();
  final fetched = await _mergeFailures(store, records, now, fetch);
  final since = now.microsecondsSinceEpoch / 1000000 - solveWindowSeconds;
  final todo = [
    for (final solve in _recentSolves(Ledger.load(files.ledger, key), since))
      if (records[recordKey(dayOf(solve.at), solve.slug)]?.theoryAtSolve ==
          null)
        solve,
  ];
  var snapshots = 0;
  if (todo.isNotEmpty) {
    final resolve = _theoryResolver(files, key, curriculum);
    for (final solve in todo) {
      // The record must exist first: snapshotTheory never creates one.
      await store.mergeSubmissions([solve], now: now);
      final taken = await store.snapshotTheory(
        dayOf(solve.at),
        solve.slug,
        resolve(solve.slug),
        now: now,
      );
      if (taken) snapshots++;
    }
  }
  final parts = [?fetched, if (snapshots > 0) _count(snapshots, 'snapshot')];
  return parts.isEmpty ? 'idle' : parts.join(', ');
}
