/// `--tomorrow`: opens tomorrow's lock window today, writing nothing
/// (`_tomorrow.py`, `cmd_tomorrow`).
///
/// The demo cannot say what the gate will want tomorrow: it deletes its ledger
/// every run. This is the same window over the real ledger with the clock one
/// day on. It can be closed, holds nothing, and uses the demo's escape and
/// outage files, so it can neither trap anyone nor spend a real escape. It
/// takes no instance lock: that would stop the harvest, and a solve made while
/// it is open would go uncredited.
library;

import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/evening.dart';
import 'package:leetcode_guard/guard/exit_codes.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/gate_today.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/tomorrow.dart';
import 'package:leetcode_guard/guard/unit_view.dart';

/// Tomorrow's verdict on the real ledger, as its first run will see it.
GateDecision decideTomorrow(RunParts parts) {
  final moment = tomorrowNow(parts.clock);
  return decideToday(
    Ledger.load(parts.files.ledger, parts.key),
    day: Day.local(moment),
    now: moment,
    key: parts.key,
    files: parts.files,
  );
}

/// Prints where tomorrow stands, and opens its lock when it would lock. 0: a
/// preview has no verdict to report; or 3 when no X server takes its window.
Future<int> cmdTomorrow(RunParts parts) async {
  final RunParts(:files, :key) = parts;
  void say(String line) => (parts.out ?? stdout).write('$line\n');

  final decision = decideTomorrow(parts);
  say(summary(decision));
  if (!decision.state.locked) {
    say('no lock tomorrow, so there is no window to show');
    return exitOk;
  }
  if (!await parts.waitForX(Duration.zero)) {
    (parts.err ?? stderr).write(
      "tomorrow's preview: no X server on ${parts.display ?? '<unset>'}; "
      'no window opened\n',
    );
    return exitNoX;
  }

  final (:post, :signIn, :username) = parts.ask();
  final probe = await fetchRecentAc(post, username);
  final ledger = Ledger.load(files.ledger, key);
  // From the cache only: checking the list live takes some 14 slowed requests
  // before the window, for a list that is only hints.
  final pool = await resolvePool(
    null,
    files.pool,
    now: parts.clock(),
    paths: parts.paths,
    solved: SolvedKnowledge(
      auth: signIn,
      slugs: {
        ...ledger.solvedSlugs,
        for (final solve in probe.submissions) solve.slug,
      },
      key: key,
      ledger: ledger,
    ),
  );
  DateTime now() => tomorrowNow(parts.clock);
  await parts.showLock(
    LockDeps(
      files: files,
      ledgerPath: files.ledger,
      escapePath: files.data('escape_history_demo.json'),
      incidentPath: files.data('network_incidents_demo.json'),
      key: key,
      post: post,
      username: username,
      auth: signIn,
      pool: pool,
      probe: probe,
      writeLedger: false,
      preview: true,
      now: now,
      phase: () => UnitView.read(
        files: files,
        key: key,
        curriculum: Curriculum.load(parts.paths.delayed.curriculum),
        day: Day.local(now()),
      ),
    ),
    .demo,
  );
  say(summary(decideTomorrow(parts)));
  return exitOk;
}
