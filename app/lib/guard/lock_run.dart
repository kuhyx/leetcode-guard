/// The bare command: decides whether a lock opens at all, and opens it
/// (`_cli.py`).
///
/// Every network call is made here, before any window exists: a fetch while
/// painting would mean no window when the network is down, and no window is
/// the way around the lock. The order of the steps is the rule; each stands
/// where it does because it once stood elsewhere and let a day go or lost one.
library;

import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/deferral.dart';
import 'package:leetcode_guard/guard/evening.dart';
import 'package:leetcode_guard/guard/exit_codes.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate_today.dart';
import 'package:leetcode_guard/guard/harvest.dart';
import 'package:leetcode_guard/guard/instance.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/nudge_server.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/unit_view.dart';

/// Which lock to run.
enum RunKind {
  /// Shows the lock; nothing is at stake.
  demo,

  /// The real one.
  production,

  /// The real one as a rung of the evening chain: it never defers, and its
  /// exit code says whether the day is paid.
  evening,
}

/// Runs the lock's window until it lets go; gives its exit code, which only
/// an evening run passes on.
typedef ShowLock = Future<int> Function(LockDeps deps, RunKind kind);

/// What a run is given from outside.
class RunParts {
  /// The real clock, terminal and night stamp, unless told otherwise.
  const new({
    required this.files,
    required this.paths,
    required this.key,
    required this.ask,
    required this.waitForX,
    required this.sync,
    required this.wasStudying,
    required this.showLock,
    this.keyFile = defaultKeyPath,
    this.nightStamp = nightLockdownStamp,
    this.hold,
    this.clock = DateTime.now,
    this.sleep = Future<void>.delayed,
    this.display,
    this.out,
    this.err,
  });

  /// The guard's files.
  final GuardFiles files;

  /// The files that order the problems.
  final OrderPaths paths;

  /// The signing key; null when it cannot be read.
  final HmacKey? key;

  /// Where [key] is; the evening rules read it afresh.
  final String keyFile;

  /// Opens the LeetCode client. Not called before the gate has started.
  final Asker Function() ask;

  /// Waits for the display.
  final XWait waitForX;

  /// Swaps the ledger at a path with the other PCs. Must not throw.
  final Future<void> Function(String ledgerPath) sync;

  /// Whether study mode was on that day when the last process stopped.
  final bool Function(Day day) wasStudying;

  /// Opens the window.
  final ShowLock showLock;

  /// The stamp of tonight's lockdown.
  final String nightStamp;

  /// Holds the exercise on the screen. A demo never uses it.
  final ScreenHold? hold;

  /// The time now.
  final DateTime Function() clock;

  /// Waits a while for wake-alarm's word on the morning.
  final Future<void> Function(Duration time) sleep;

  /// The name of the display, for the message that there is none.
  final String? display;

  /// Where to print; null is the terminal.
  final StringSink? out;

  /// Where to complain; null is the terminal.
  final StringSink? err;
}

/// Arms the gate; opens a window only if today is not already settled. Gives
/// the exit code.
Future<int> cmdLock(RunParts parts, RunKind kind) async {
  final RunParts(:files, :keyFile, :waitForX, :err) = parts;
  switch (kind) {
    case .evening:
      final early = await eveningPreflight(
        files.ledger,
        waitForX: waitForX,
        keyFile: keyFile,
        now: parts.clock(),
        out: parts.out,
        err: err,
      );
      if (early != null) return early;
    case .production:
      // The timer catches up before X is there. Wait before the instance lock:
      // whoever holds that stalls the harvest.
      await waitForX(null);
    case .demo:
      if (!await waitForX(Duration.zero)) {
        (err ?? stderr).write(
          'demo lock: no X server on ${parts.display ?? '<unset>'}; '
          'no window opened\n',
        );
        return exitNoX;
      }
  }
  final instance = takeInstance(files.data('instance.lock'));
  if (instance == null) {
    // Two waiters behind the workout lock would clear the gate twice.
    (err ?? stderr).write('another leetcode-guard run is already active\n');
    return kind == .evening
        ? busyExit(files.ledger, keyFile: keyFile, now: parts.clock(), err: err)
        : exitOk;
  }
  try {
    return await _run(parts, kind);
  } finally {
    instance.release();
  }
}

Future<int> _run(RunParts parts, RunKind kind) async {
  final RunParts(:files, :key) = parts;
  int stop(String why) {
    (parts.out ?? stdout).write('$why\n');
    return exitOk;
  }

  final demo = kind == .demo;
  final gated = kind == .production;
  final now = parts.clock();
  final day = Day.local(now);
  if (!demo && day < gateStart) {
    return stop('gate not active until ${gateStart.key}; nothing to do');
  }
  if (gated) {
    // Nothing is written, so that the next run decides again.
    final why = await deferForMorning(
      files.wakeAlarm('morning_session.json'),
      key: key,
      clock: parts.clock,
      wait: true,
      sleep: parts.sleep,
    );
    if (why != null) return stop('deferred: $why; not arming this run');
  }

  final (:post, :signIn, :username) = parts.ask();
  final ledgerPath = demo ? files.data('ledger_demo.json') : files.ledger;
  if (demo) {
    // A fresh ledger, so that a demo wants one solve made after it began.
    final old = File(ledgerPath);
    if (old.existsSync()) old.deleteSync();
  } else {
    // First: every PC must decide on the same ledger, and a new PC must not
    // seed one of its own.
    await parts.sync(ledgerPath);
  }
  final ledger = Ledger.load(ledgerPath, key);
  final decision = decideToday(
    ledger,
    day: day,
    now: now,
    key: key,
    files: files,
    demo: demo,
  );
  if (!decision.state.locked && !demo) {
    // A day paid from the bank is settled once the charge is on the disk.
    decision.apply(ledger, ledgerPath);
    if (gated || eveningPaid(ledgerPath, keyFile: parts.keyFile, now: now)) {
      return stop('already unlocked: ${decision.reason}');
    }
  }
  if (gated) {
    // After the decision, so that a day paid from the bank is still settled.
    final why = deferForNight(now, path: parts.nightStamp);
    if (why != null) return stop('deferred: $why; not arming this run');
  }

  final probe = await fetchRecentAc(post, username);
  if (!demo) {
    // Only for the status window; the gate never reads it.
    await refreshProgress(
      post,
      username,
      files.data('progress_cache.json'),
      now: epochSeconds(now),
    );
  }
  if (gated && needsSeeding(ledger) && probe.usable) {
    // This gate would want a solve made after now, and the lock takes away the
    // browser. Never write that as a charge: deleting the ledger would then
    // earn a day, where this way it only skips a run.
    seedLedger(
      ledger,
      probe,
      day: day,
      make: EntryMaker(now: now, key: key),
      path: ledgerPath,
    );
    return stop(
      'seeded a new ledger; not arming this run -- the next one gates',
    );
  }
  final pool = await resolvePool(
    post,
    files.pool,
    now: now,
    paths: parts.paths,
    solved: SolvedKnowledge(
      auth: signIn,
      // The probe covers the time since the last harvest, and a demo's ledger
      // is empty.
      slugs: {
        ...ledger.solvedSlugs,
        for (final solve in probe.submissions) solve.slug,
      },
      key: key,
      ledger: ledger,
    ),
  );
  String own(String name) =>
      files.data(demo ? '${name}_demo.json' : '$name.json');
  final code = await parts.showLock(
    LockDeps(
      files: files,
      ledgerPath: ledgerPath,
      escapePath: own('escape_history'),
      incidentPath: own('network_incidents'),
      key: key,
      post: post,
      username: username,
      auth: signIn,
      pool: pool,
      probe: probe,
      now: parts.clock,
      syncOnClose: !demo,
      nudgePort: nudgePort,
      // After every deferral: only a run that arms looks.
      resumeStudy: gated && parts.wasStudying(day),
      hold: demo ? null : parts.hold,
      phase: () => UnitView.read(
        files: files,
        key: key,
        curriculum: Curriculum.load(parts.paths.delayed.curriculum),
        day: Day.local(parts.clock()),
        ledgerPath: ledgerPath,
      ),
    ),
    kind,
  );
  return kind == .evening ? code : exitOk;
}
