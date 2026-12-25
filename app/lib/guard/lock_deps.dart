/// What the lock is given and what one run of it changes (`_lock_deps.py`,
/// `_lock_state.py`).
///
/// What its parts ask of each other is in `lock_parts.dart`.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/launch_watch.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:leetcode_guard/guard/network_incident.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/unit_view.dart';

/// How often a real lock asks LeetCode for new solves.
const pollInterval = Duration(seconds: 30);

/// How often a demo asks.
const demoPollInterval = Duration(seconds: 10);

void _afterTimer(Duration delay, void Function() body) => Timer(delay, body);

final Stopwatch _sinceStart = Stopwatch()..start();

Duration _uptime() => _sinceStart.elapsed;

/// Everything the lock needs. The optional parts are off, so that a test or a
/// demo touches no network and no desktop unless it asks to.
class LockDeps {
  /// The files, the client's answers so far, and what else to switch on.
  new({
    required this.files,
    required this.ledgerPath,
    required this.escapePath,
    required this.incidentPath,
    required this.key,
    required this.post,
    required this.username,
    required this.auth,
    required this.pool,
    required this.probe,
    this.writeLedger = true,
    this.now = DateTime.now,
    this.uptime = _uptime,
    this.after = _afterTimer,
    this.syncOnClose = false,
    this.nudgePort,
    this.waitTurn = true,
    this.resumeStudy = false,
    this.preview = false,
    this.diagnose = classifyNetwork,
    this.phase,
    this.hold,
  });

  /// The guard's files.
  final GuardFiles files;

  /// The ledger this run works on; a demo has its own.
  final String ledgerPath;

  /// The history of the ordinary way out; a demo has its own.
  final String escapePath;

  /// The history of network incidents; a demo has its own.
  final String incidentPath;

  /// The signing key; null when it cannot be read.
  final HmacKey? key;

  /// Asks LeetCode.
  final Post post;

  /// The LeetCode account.
  final String username;

  /// The sign-in.
  final SignIn auth;

  /// The problems to suggest. Solved ones are taken off it while it is shown.
  PoolResolution pool;

  /// What LeetCode said before the window opened.
  final SolveProbe probe;

  /// Whether this run may write the ledger.
  final bool writeLedger;

  /// The time now.
  final DateTime Function() now;

  /// Time that never jumps, for measuring how long something took.
  final Duration Function() uptime;

  /// Runs something later.
  final After after;

  /// Push the ledger to the sync repo when the lock lets go.
  final bool syncOnClose;

  /// Where to listen for the browser's "Accepted" bell; null opens no port.
  final int? nudgePort;

  /// Whether to queue behind higher lockers before the window opens.
  final bool waitTurn;

  /// Start in study mode: it was on when the last process stopped.
  final bool resumeStudy;

  /// A demo window over the real ledger, with the debt and the due cards. It
  /// can show tomorrow but never pay it: [writeLedger] is off.
  final bool preview;

  /// Finds out why LeetCode cannot be reached.
  final Future<NetworkDiagnosis> Function() diagnose;

  /// The current unit, read once per poll; null shows today's plain list. When
  /// it throws, the lock keeps the last screen it read.
  final UnitView Function()? phase;

  /// Holds the exercise on the screen; null opens a plain browser.
  final ScreenHold? hold;
}

/// What one run of the lock is, and whether it is still running.
class RunState {
  /// A run that began at [started] of [LockDeps.uptime].
  new({required this.demo, required this.started});

  /// Whether nothing is at stake: a close button, and no marker for a restart.
  final bool demo;

  /// When it began.
  final Duration started;

  /// Whether it has let go.
  bool closed = false;

  /// How long to wait between two polls.
  Duration get interval => demo ? demoPollInterval : pollInterval;
}

/// The two rationed ways out.
class EscapeKit {
  /// The ordinary one, and the one for a network that is down.
  const new({required this.ordinary, required this.incidents});

  /// For a day on which solving does not happen.
  final EscapeTracker ordinary;

  /// For a day this machine is offline. It does not use up [ordinary].
  final EscapeTracker incidents;
}

/// The network outage the lock is riding out, if any.
class OutageState {
  /// Why LeetCode cannot be reached; found once per outage.
  NetworkDiagnosis? diagnosis;

  /// What the screen says about it.
  String? note;

  /// Set while a written account of the outage unlocks the day.
  IncidentPolicy? policy;

  /// When [policy] was set, by [LockDeps.uptime].
  Duration? since;

  /// Forgets the outage: LeetCode answers again.
  void clear() {
    diagnosis = null;
    note = null;
    policy = null;
    since = null;
  }
}
