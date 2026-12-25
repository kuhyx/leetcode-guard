/// `leetcode due`, `leetcode --cluster <name>` and `leetcode --retest <slug>`
/// (`leetcode_coach/cluster_cli.py`, DOCS-coach-spec.md decisions 10 and 12).
///
/// A re-test is a fresh session that must not end in a submission on
/// LeetCode: a resubmission mints a gate credit. A `retest` event is written
/// only if the session reached a post-mortem, so quitting early does not use
/// the re-test up. The live check of `--cluster` fails open: if LeetCode
/// cannot be asked, the problem is served.
library;

import 'package:leetcode_guard/guard/coach/guard_bridge.dart';
import 'package:leetcode_guard/guard/coach/problem_history.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach_real.dart';
import 'package:leetcode_guard/guard/coach_view.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// The first words that are for [clusterMain].
const clusterCommands = {'due', '--cluster', '--retest'};

const _usage =
    'usage: leetcode due | --cluster <name> [--dry-run] | '
    '--retest <slug> [--dry-run]';
const _stages = 2;
const _coldRetest =
    '[cold re-test] kuhy solved this problem before. This is a cold '
    're-test: fresh session, no hints or code from last time, requirement '
    "list first as usual. Judge the solution by running the statement's "
    'examples locally with node, not on LeetCode. Tell kuhy: do NOT submit '
    'on LeetCode, a resubmission mints a gate credit.';

/// Starts a session with [words] and gives its exit code. [cluster] is what
/// `LEETCODE_COACH_CLUSTER` must be in it; null: the variable must be unset.
typedef Start = Future<int> Function(List<String> words, String? cluster);

/// Whether LeetCode reports an Accepted answer for [slug].
typedef Accepted = Future<bool> Function(String slug);

/// Asks LeetCode with the credentials in [files]; false if it cannot say.
Accepted acceptedOnLeetCode(
  GuardFiles files, {
  Future<Set<String>> Function(GuardFiles, Iterable<String>) solved =
      solvedSlugs,
}) => (slug) async {
  try {
    return (await solved(files, [slug])).contains(slug);
  } on Object catch (error) {
    guardLog('live solved-check for $slug raised; serving it: $error');
    return false;
  }
};

class _Run {
  new(
    this.start,
    this.logs,
    String clusters,
    this.out,
    this.err, {
    required this.dry,
  }) : coach = realCoach(clusters, logs.clock);

  final Start start;
  final SessionLogs logs;
  final Coach coach;
  final StringSink out;
  final StringSink err;
  final bool dry;

  int due() {
    final rows = coach.dueRetests(logs.folder);
    if (rows.isEmpty) out.writeln('no re-tests due');
    for (final row in rows) {
      final slug = pythonStr(row['slug']);
      final cluster = switch (row['cluster']) {
        final String name when name.isNotEmpty => name,
        _ => 'no cluster',
      };
      out.writeln(
        '${row['due']}  $slug  re-test ${row['stage']}/$_stages  '
        '($cluster)  ->  ${coach.retestCommand(slug)}',
      );
    }
    return 0;
  }

  Future<int> retest(String slug) async {
    final (started: _, :solved, :retests) = problemHistory(logs.folder, slug);
    if (solved == null) {
      err.writeln('$slug is not solved yet (no code + post-mortem logged)');
      return 1;
    }
    if (retests >= _stages) {
      out.writeln(
        'both re-tests of $slug are done; practise it with `leetcode $slug`',
      );
      return 0;
    }
    final stage = retests + 1;
    out.writeln('cold re-test $stage/$_stages: $slug (solved ${solved.key})');
    if (dry) return 0;
    String? cluster;
    for (final MapEntry(:key, :value) in coach.loadClusters().entries) {
      if (value.any((problem) => problem['slug'] == slug)) {
        cluster = key;
        break;
      }
    }
    int postmortems() => countEvents(logs.folder, slug, 'postmortem');
    final before = postmortems();
    final code = await start([slug, _coldRetest], cluster);
    if (postmortems() > before) {
      appendEvent(logs, slug, {
        'event': 'retest',
        'stage': stage,
        'cluster': cluster,
      });
      out.writeln('re-test $stage/$_stages logged for $slug');
    } else {
      out.writeln(
        're-test not logged: the session ended without a post-mortem; '
        'rerun `leetcode --retest $slug`',
      );
    }
    return code;
  }

  Future<int> cluster(String name, Accepted accepted) async {
    final clusters = coach.loadClusters();
    final problems = clusters[name];
    if (problems == null) {
      err.writeln(
        'unknown cluster ${pythonRepr(name)}; known: '
        '${clusters.keys.join(', ')}',
      );
      return 1;
    }
    for (final row in coach.dueRetests(logs.folder)) {
      if (row['cluster'] != name) continue;
      out.writeln('re-test due: ${row['slug']} (due ${row['due']})');
      return await retest(pythonStr(row['slug']));
    }
    final slug = await nextNew(logs.folder, problems, accepted);
    if (slug == null) {
      out.writeln('$name: every problem is started or accepted on LeetCode');
      return 0;
    }
    final number = problems.firstWhere((p) => p['slug'] == slug)['id'];
    out.writeln('next in $name: $slug (#${pythonStr(number)})');
    return dry ? 0 : await start([slug], name);
  }
}

/// Runs `due`, `--cluster <name>` or `--retest <slug>` from [argv], with the
/// cluster file at [clusters].
Future<int> clusterMain(
  List<String> argv, {
  required Start start,
  required Accepted accepted,
  required SessionLogs logs,
  required String clusters,
  required StringSink out,
  required StringSink err,
}) async {
  final run = _Run(
    start,
    logs,
    clusters,
    out,
    err,
    dry: argv.contains('--dry-run'),
  );
  switch ([...argv.where((word) => word != '--dry-run')]) {
    case ['due']:
      return run.due();
    case ['--cluster', final name]:
      return await run.cluster(name, accepted);
    case ['--retest', final slug]:
      return await run.retest(slug);
    default:
      err.writeln(_usage);
      return 1;
  }
}
