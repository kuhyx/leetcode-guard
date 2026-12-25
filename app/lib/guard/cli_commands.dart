/// The subcommands that print and exit: probe, status, check, cache, login
/// and sync (`_cli_commands.py`).
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/deferral.dart';
import 'package:leetcode_guard/guard/exit_codes.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate_today.dart';
import 'package:leetcode_guard/guard/harvest.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/login.dart' as cookies;
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/phone_errors.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/statements.dart';
import 'package:leetcode_guard/guard/status.dart';
import 'package:leetcode_guard/guard/status_projection.dart';
import 'package:leetcode_guard/guard/status_text.dart';
import 'package:leetcode_guard/guard/sync.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// How many problem texts are kept for a day without network.
const statementCacheCount = 50;

/// The projection's typed entries, from the flags; [by] is year end when null.
///
/// A goal without `=` keeps its own text as the name, so that the report's
/// check names it.
ProjectionInputs projectionInputs(
  Day today,
  String? by,
  int? price,
  List<String>? goals,
) {
  final standard = ProjectionInputs.standard(today);
  final texts = <String, String>{};
  for (final spec in goals ?? const <String>[]) {
    final at = spec.indexOf('=');
    final name = at < 0 ? spec : spec.substring(0, at);
    texts[pythonStrip(name)] = at < 0 ? '?' : spec.substring(at + 1);
  }
  return ProjectionInputs(
    targetText: by ?? standard.targetText,
    priceText: price == null ? standard.priceText : '$price',
    goalTexts: texts,
  );
}

/// The subcommands of one run; each gives its exit code.
class Commands {
  /// Commands about [files] at [now], printing lines through [out].
  const new({
    required this.files,
    required this.paths,
    required this.key,
    required this.now,
    required this.out,
    this.open = openLeetCode,
    this.nightStamp = nightLockdownStamp,
  });

  /// Whose files.
  final GuardFiles files;

  /// What the order of the suggestions is made of.
  final OrderPaths paths;

  /// Signs and checks; null when it cannot be read.
  final HmacKey? key;

  /// When this runs.
  final DateTime now;

  /// Prints one text and a newline.
  final void Function(String text) out;

  /// Makes the client.
  final Asker Function(GuardFiles files) open;

  /// Where the night lockdown says when it locked.
  final String nightStamp;

  Future<PoolResolution> _pool(Asker asker) {
    final ledger = Ledger.load(files.ledger, key);
    return resolvePool(
      asker.post,
      files.pool,
      now: now,
      solved: SolvedKnowledge(
        auth: asker.signIn,
        slugs: ledger.solvedSlugs,
        key: key,
        ledger: ledger,
      ),
      paths: paths,
    );
  }

  static String _verdict(SolveProbe probe) =>
      '${probe.usable ? 'ok' : 'unverifiable'} -- ${probe.reason}';

  static String _time(int seconds) =>
      isoLocal(DateTime.fromMillisecondsSinceEpoch(seconds * 1000))
          .substring(0, 19)
          .replaceFirst('T', ' ');

  /// What the gate sees: the solves, the problem list and its order.
  Future<int> probe() async {
    final asker = open(files);
    out('username: ${asker.username}');
    out('auth:     ${asker.signIn.note}');
    final probe = await fetchRecentAc(asker.post, asker.username);
    out('\nprobe:    ${_verdict(probe)}');
    for (final solve in probe.submissions) {
      out(
        '  ${_time(solve.timestamp)}  ${solve.slug} (${solve.lang}) '
        'id=${solve.id}',
      );
    }
    final pool = await _pool(asker);
    out(
      '\npool:     ${pool.problems.length} problems from ${pool.source.label}',
    );
    for (final note in pool.notes) {
      out('  note: $note');
    }
    out('\ntop $suggestionCount suggestions:');
    for (final (index, problem)
        in pool.problems.take(suggestionCount).indexed) {
      out(
        '  ${'${index + 1}'.padLeft(2)}. ${problem.title} '
        '-- ${problem.difficulty} - ${oneDecimal(problem.acceptance)}% '
        'acceptance',
      );
      out('      https://leetcode.com/problems/${problem.slug}/');
    }
    return probe.usable ? exitOk : exitUnverifiable;
  }

  /// The position from disk. With [by], [price] or [goals] it also asks
  /// LeetCode for the solved counts and prints the projection.
  Future<int> status({String? by, int? price, List<String>? goals}) async {
    final snapshot = await gatherStatus(
      files: files,
      paths: paths,
      key: key,
      now: now,
    );
    out(formatStatus(snapshot));
    phoneErrorLines(phoneErrorsFile(files), now).forEach(out);
    final code = snapshot.verdict.locked ? exitLocked : exitOk;
    if (by == null && price == null && goals == null) return code;
    final inputs = projectionInputs(Day.local(now), by, price, goals);
    final report = buildReport(
      snapshot,
      await fetchLiveProgress(files, now: now, open: open),
      inputs,
      files: files,
      now: now,
    );
    out('\nsolved now');
    for (final line in report.nowLines()) {
      out('  $line');
    }
    out('\nby ${inputs.targetText}');
    for (final line in [...report.thenLines(), ...report.goalLines()]) {
      out('  $line');
    }
    return report.projection == null || report.goalProblem != null
        ? exitUnverifiable
        : code;
  }

  /// Today's decision against live data. Writes nothing.
  Future<int> check() async {
    final asker = open(files);
    final day = Day.local(now);
    final ledger = Ledger.load(files.ledger, key);
    final morning = await deferForMorning(
      files.wakeAlarm('morning_session.json'),
      key: key,
      clock: () => now,
    );
    final evening = deferForNight(now, path: nightStamp);
    out('ledger     ${ledger.entries.length} entries from ${files.ledger}');
    out('integrity  ${ledger.keyReadable ? 'on' : 'OFF (key unreadable)'}');
    out('morning    ${morning ?? 'no exemption in force'}');
    out('evening    ${evening ?? 'no lockdown yet tonight'}');
    final probe = await fetchRecentAc(asker.post, asker.username);
    out('probe      ${_verdict(probe)}');
    if (needsSeeding(ledger)) {
      // Seeding comes before the first harvest and claims every solve.
      out(
        'seeding    first run: ${probe.submissions.length} existing '
        'submissions would be marked already-seen',
      );
      out('harvest    would mint 0 credits (seeding claims them all)');
    } else {
      final found = harvest(
        ledger,
        probe,
        day: day,
        make: EntryMaker(now: now, key: key),
      );
      out(
        'harvest    would mint ${found.gained} credits '
        '(${found.alreadyKnown} known)',
      );
    }
    final decision = decideToday(
      ledger,
      day: day,
      now: now,
      key: key,
      files: files,
    );
    final balance = decision.balance;
    out(
      'balance    ${balance.credits} earned - ${balance.charged} spent '
      '= ${balance.available}',
    );
    out(
      'today      ${day.key}, ${decision.debt.costPhrase(day, decision.cost)}',
    );
    out('debt       ${decision.debt.summary}');
    out('decision   ${decision.state.label} -- ${decision.reason}');
    if (decision.needed > 0) out('needed     ${decision.needed} more');
    out('\n(nothing was written)');
    return decision.state.locked ? exitLocked : exitOk;
  }

  /// Saves the first problems' texts, for a lock without network.
  Future<int> cacheStatements() async {
    final asker = open(files);
    final pool = await _pool(asker);
    final targets = pool.problems.take(statementCacheCount).toList();
    if (targets.isEmpty) {
      out('no problems to cache -- refresh the pool first (--probe)');
      return exitLocked;
    }
    out('fetching ${targets.length} statements (one request each)...');
    final fetched = await fetchStatements(asker.post, targets);
    final path = files.data('statements_cache.json');
    writeStatements(path, fetched.statements, fetchedAt: epochSeconds(now));
    out('statements ${fetched.reason}');
    out('written to $path');
    return fetched.complete ? exitOk : exitLocked;
  }

  /// Asks for the cookies and saves them when LeetCode takes them.
  ///
  /// [address], [reader] and [write] are `login`'s.
  Future<int> login({
    Uri? address,
    String? Function()? reader,
    void Function(String text)? write,
  }) async {
    final saved = await cookies.login(
      files.config('cookies.json'),
      address: address,
      reader: reader,
      write: write,
    );
    return saved ? exitOk : exitLocked;
  }

  /// Renews the solved counts, then runs [mirror], the ledger's sync.
  Future<int> sync(Future<SyncResult> Function() mirror) async {
    await fetchLiveProgress(files, now: now, open: open);
    final result = await mirror();
    out(
      'sync       ${result.pushed ? 'pushed' : 'not pushed'} '
      '-- ${result.reason}',
    );
    out('records    ${result.recordCount} total, ${result.mergedIn} merged in');
    return result.pushed ? exitOk : exitLocked;
  }
}
