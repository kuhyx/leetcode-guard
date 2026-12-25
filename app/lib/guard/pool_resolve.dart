/// The suggestion list and an honest account of where it came from
/// (`_pool_resolve.py`): the one place that decides what the lock offers.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/delayed_plan.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/live_solved.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/pool_fetch.dart';
import 'package:leetcode_guard/guard/pool_rank.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/theory.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/unit_rank.dart';

/// How long the pool cache is current.
const int poolTtlSeconds = 7 * 86400;

/// How many problems are suggested, and confirmed live.
const suggestionCount = 14;

/// What to say when the list is empty.
const noSuggestionsNote =
    'No suggestions available -- pick any LeetCode problem you like. Any '
    'accepted submission counts, including premium problems.';

/// Where the list came from.
enum PoolSource {
  /// Fetched now.
  live('live'),

  /// The current cache.
  cache('cache'),

  /// An old cache, the refresh having failed or not been tried.
  staleCache('stale-cache'),

  /// Nowhere: the list is empty.
  none('none');

  new(this.label);

  /// The name Python gives it.
  final String label;
}

/// Everything known about which problems are already solved.
class SolvedKnowledge {
  /// What [auth] and the ledger know.
  const new({
    required this.auth,
    this.slugs = const {},
    this.verifyLimit = suggestionCount,
    this.key,
    this.ledger,
  });

  /// The sign-in; its note is always shown.
  final SignIn auth;

  /// The locally recorded solves: a lower bound.
  final Set<String> slugs;

  /// How many of the ranked problems to confirm live, one request each.
  final int verifyLimit;

  /// Verifies the cache and the theory phase, and signs a new cache.
  final HmacKey? key;

  /// The signed credits' times for the delayed checks; null holds nothing.
  final Ledger? ledger;
}

/// The files the order is made from.
typedef OrderPaths = ({DelayedPaths delayed, String phase});

/// The suggestion list and where it came from.
class PoolResolution {
  /// A resolved list.
  const new({
    required this.problems,
    required this.source,
    required this.notes,
    this.blocks,
    this.delayed = const [],
  });

  /// The problems, best first.
  final List<Problem> problems;

  /// Where they came from.
  final PoolSource source;

  /// What to tell the user about them.
  final List<String> notes;

  /// The curriculum order they were ranked by; null is acceptance order.
  final Blocks? blocks;

  /// The slug and offer time of each delayed check on the list.
  final List<(String, double)> delayed;

  /// The slugs of [delayed].
  Set<String> get delayedSlugs => {for (final (slug, _) in delayed) slug};

  /// Whether there is nothing to suggest.
  bool get empty => problems.isEmpty;

  /// The first [limit] problems, with every offered delayed check kept in: one
  /// that ranks below takes the place of a row at the end.
  List<Problem> window(int limit) {
    // Python slices: a negative limit drops that many rows at the end.
    final end = limit < 0 ? max(problems.length + limit, 0) : limit;
    final head = problems.take(end).toList();
    final wanted = delayedSlugs;
    if (wanted.isEmpty) return head;
    wanted.removeAll([for (final problem in head) problem.slug]);
    final extra = [
      for (final problem in problems.skip(head.length))
        if (wanted.contains(problem.slug)) problem,
    ];
    if (extra.isEmpty) return head;
    final keep = max(limit - extra.length, 0);
    return [...head.take(keep), ...extra.take(max(limit - keep, 0))];
  }
}

typedef _Run = ({
  Post? post,
  DateTime now,
  SolvedKnowledge solved,
  OrderPaths paths,
  List<String> notes,
});

/// The ranked list for this run, from the network or the cache at [cachePath].
///
/// A null [post] answers from the cache only.
Future<PoolResolution> resolvePool(
  Post? post,
  String cachePath, {
  required DateTime now,
  required SolvedKnowledge solved,
  required OrderPaths paths,
  double ttl = poolTtlSeconds + 0.0,
}) async {
  final notes = [
    solved.auth.note,
    if (solved.slugs.isNotEmpty) ledgerNote(solved.slugs.length),
  ];
  final run = (
    post: post,
    now: now,
    solved: solved,
    paths: paths,
    notes: notes,
  );
  final at = epochSeconds(now);
  final cached = ProblemPool.load(cachePath, solved.key);
  if (cached != null &&
      (post == null
          ? cached.isFresh(now: at, ttl: ttl)
          : cached.isCurrent(now: at, ttl: ttl))) {
    return await _resolved(run, cached.problems, PoolSource.cache);
  }
  if (post != null) {
    final fetched = await fetchPool(post);
    if (fetched.problems.isNotEmpty) {
      // A partial pool over a good one would fail the theory phase closed.
      if (!fetched.complete &&
          cached != null &&
          cached.verified &&
          cached.complete) {
        guardLog(
          'pool refresh incomplete (${fetched.reason}): kept the last complete '
          'problem list',
        );
        notes.add(refreshFailedNote(fetched.reason));
        return await _resolved(run, cached.problems, PoolSource.staleCache);
      }
      if (!fetched.complete) {
        notes.add('Problem list may be incomplete: ${fetched.reason}.');
      }
      ProblemPool(
        problems: fetched.problems,
        fetchedAt: at,
        complete: fetched.complete,
      ).save(cachePath, solved.key);
      return await _resolved(run, fetched.problems, PoolSource.live);
    }
    notes.add(refreshFailedNote(fetched.reason));
  }
  if (cached != null) {
    notes.add(staleNote(cached, now: at));
    return await _resolved(run, cached.problems, PoolSource.staleCache);
  }
  guardLog('no problem pool available: no live fetch and no cache');
  notes.add(noSuggestionsNote);
  return PoolResolution(
    problems: const [],
    source: PoolSource.none,
    notes: notes,
  );
}

// Fenced: the lock is about to open, so whatever the tutor reader or the unit
// focus does wrong must cost the order, never the lock.
(Blocks?, RankKey?) _ordering(_Run run, List<Problem> problems) {
  final (:delayed, :phase) = run.paths;
  try {
    final curriculum = Curriculum.load(delayed.curriculum);
    if (curriculum == null) return (null, null);
    final tutor = TutorFiles(delayed.tutor, run.solved.key);
    final blocks = Blocks(curriculum, TutorCards(tutor).theory(curriculum));
    final key = focusKey(
      blocks,
      problems,
      run.solved.slugs,
      tutor: tutor,
      phaseFile: PhaseFile(phase, run.solved.key),
    );
    return (blocks, key);
  } on Object catch (error, stack) {
    guardLog(
      'theory order unavailable, using acceptance order: '
      '${error.runtimeType}\n$stack',
    );
    return (null, null);
  }
}

Future<PoolResolution> _resolved(
  _Run run,
  List<Problem> problems,
  PoolSource source,
) async {
  final (:post, :now, :solved, :paths, :notes) = run;
  final (blocks, key) = _ordering(run, problems);
  final ranked = rankPool(problems, solved: solved.slugs, block: key);
  // Held twins leave after the ranking, so the phase saw the full pool.
  final ledger = solved.ledger;
  final plan = ledger == null
      ? const DelayedPlan()
      : readPlan(
          ledger,
          solved.slugs,
          now: epochSeconds(now),
          paths: paths.delayed,
        );
  final (verified, evidence) = await verifyLive(
    withoutHeld(ranked, plan),
    post: post,
    limit: solved.verifyLimit,
  );
  final (shown, delayed) = withRequeued(verified, problems, plan, key);
  if (liveNote(evidence) case final note?) notes.add(note);
  if (shown.isEmpty) notes.add(noSuggestionsNote);
  return PoolResolution(
    problems: shown,
    source: source,
    notes: notes,
    blocks: blocks,
    delayed: delayed,
  );
}
