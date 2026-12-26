/// Everything the guard knows, gathered into one object.
///
/// Offline and read-only.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/network_incident.dart';
import 'package:leetcode_guard/guard/off_days.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/snapshot_lock.dart';
import 'package:leetcode_guard/guard/status.dart';
import 'package:leetcode_guard/guard/status_extra.dart';
import 'package:leetcode_guard/guard/status_model.dart';
import 'package:leetcode_guard/guard/status_projection.dart';
import 'package:leetcode_guard/guard/status_timer.dart';

/// How this machine is set up.
typedef GateSetup = ({
  String startDate,
  bool inForce,
  bool syncConfigured,
  bool cookiesConfigured,
  String ledgerPath,
});

/// The gate decision plus every other readable fact.
class FullStatus {
  /// The facts of one moment.
  const new({
    required this.gate,
    required this.ledger,
    required this.escape,
    required this.incidents,
    required this.poolCache,
    required this.statementCache,
    required this.timer,
    required this.setup,
    required this.progress,
    required this.lock,
    required this.keptSick,
  });

  /// What the gate says now.
  final StatusSnapshot gate;

  /// The solve history.
  final LedgerStats ledger;

  /// The uses of the escape hatch.
  final BudgetStatus escape;

  /// The network incidents.
  final BudgetStatus incidents;

  /// The problem list on disk.
  final CacheStatus poolCache;

  /// The offline statements on disk.
  final CacheStatus statementCache;

  /// Whether systemd will fire.
  final TimerStatus timer;

  /// What is configured.
  final GateSetup setup;

  /// The solved counts as last mirrored, or null if never.
  final Progress? progress;

  /// The rows the PC lock shows, as the snapshot's `status.lock`.
  final Map<String, Object?> lock;

  /// Whether the gate's day is a sick day that keeps this gate on.
  final bool keptSick;
}

/// Reads everything at [now]. Touches no network and writes nothing.
Future<FullStatus> gatherFull({
  required GuardFiles files,
  required OrderPaths paths,
  required HmacKey? key,
  required DateTime now,
  Systemctl systemctl = runSystemctl,
  Which which = findProgram,
  Map<String, String>? environment,
}) async {
  final today = Day.local(now);
  final gate = await gatherStatus(
    files: files,
    paths: paths,
    key: key,
    now: now,
  );
  final ledger = Ledger.load(files.ledger, key);
  BudgetStatus budget(EscapePolicy policy, String file, String label) =>
      BudgetStatus(
        EscapeTracker(policy, files.data(file), key),
        label,
        today: utcDay(now),
      );
  return FullStatus(
    gate: gate,
    ledger: LedgerStats.of(ledger, today: today),
    escape: budget(guardEscape, 'escape_history.json', 'Escape hatch'),
    incidents: budget(
      incidentEscape,
      'network_incidents.json',
      'Network incidents',
    ),
    poolCache: CacheStatus.read(
      files.pool,
      'Problem pool',
      'problems',
      now: now,
    ),
    statementCache: CacheStatus.read(
      files.data('statements_cache.json'),
      'Offline statements',
      'statements',
      now: now,
    ),
    timer: await gatherTimer(run: systemctl),
    setup: (
      startDate: gateStart.key,
      inForce: !(today < gateStart),
      syncConfigured: _exists(files.config('sync_token')),
      cookiesConfigured: _exists(files.config('cookies.json')),
      ledgerPath: files.ledger,
    ),
    progress: cachedProgress(files),
    lock: await gatherLock(
      gate.verdict,
      decision: gate.decision,
      gate.unit.view,
      ledger,
      files: files,
      paths: paths,
      key: key,
      now: now,
      which: which,
      environment: environment,
    ),
    keptSick: _keptSick(OffDays.read(files), Day.parse(gate.day)),
  );
}

bool _exists(String path) =>
    FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

bool _keptSick(OffDays off, Day? day) =>
    day != null && off.isSickKeeping(day, Locker.leetcode);

/// Why the gate is in the state it is, in the order the checks run.
List<String> explainNotTriggered(FullStatus full) {
  final gate = full.gate;
  final verdict = gate.verdict;
  final setup = full.setup;
  final banked = gate.balance.credits - gate.balance.charged + gate.cost;
  final state = switch (verdict.state) {
    _ when verdict.locked => 'It WOULD lock right now: ${verdict.reason}',
    'already-charged' =>
      'Today was already settled by an earlier run, so a second run is a '
          'no-op. That is what makes the afternoon retry free.',
    'charged' =>
      'You had $banked credit(s) banked and ${gate.weekday} costs '
          '${gate.cost}, so the day was paid for without asking you to solve '
          'anything.',
    'sick-day' =>
      'Today is a declared sick day: the gate stands down, charges nothing '
          'and adds nothing to the debt. A solve still earns credit.',
    'focus-day' =>
      'Today is a ${verdict.reason}: the gate stands down, charges nothing, '
          'costs 0 and adds nothing to the debt. A solve still earns credit.',
    'not-started' when setup.inForce => verdict.reason,
    _ => null,
  };
  final timer =
      'The systemd timer is NOT enabled (${full.timer.detail}), so the gate '
      'would not have fired at all today.';
  // The gate's own reason says the same, so it is not repeated as the state.
  final early =
      'The gate is not in force until ${setup.startDate}; every scheduled run '
      'exits immediately until then.';
  const kept =
      'Today is a sick day that keeps leetcode: the gate locks, prices and '
      'owes exactly as on any other day.';
  return [
    if (!full.timer.enabled) timer,
    if (!setup.inForce) early,
    ?state,
    if (full.keptSick) kept,
    ..._warnings(gate),
  ];
}

/// Anything wrong with the ledger itself, whatever the verdict.
List<String> _warnings(StatusSnapshot gate) {
  final balance = gate.balance;
  final refused =
      '${balance.discounted} credit(s) in the ledger were REFUSED (bad '
      'signature, or written by another device) -- which may be why the '
      'balance is lower than you expect.';
  return [
    if (balance.discounted > 0) refused,
    if (balance.tampered > 0)
      '${balance.tampered} ledger entries failed their signature check.',
    if (balance.unparsable > 0)
      '${balance.unparsable} ledger rows could not be read at all.',
    if (!balance.integrityOk)
      'Ledger integrity checking is OFF -- the HMAC key is unreadable.',
    if (!gate.clockTrusted)
      'The system clock has moved backwards past a settled day.',
  ];
}
