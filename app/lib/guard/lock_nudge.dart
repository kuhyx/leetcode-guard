/// Turns the browser's bell into a short burst of checks (`_lock_nudge.py`).
///
/// LeetCode's list of solves can lag the verdict the browser showed, so one
/// look is not enough. The bell is not authenticated: rings within the
/// cooldown are dropped, so a burst never overlaps another.
library;

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/nudge_server.dart';

/// When to look again after the check a ring starts.
const nudgeRetries = [
  Duration(milliseconds: 250),
  Duration(milliseconds: 500),
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
];

/// How long "being checked" may stay up after the last look, whatever that
/// says: a forged ring must not leave a claim on the screen.
const nudgeGrace = Duration(seconds: 1);

/// The least time between two bursts; not shorter than one.
const nudgeCooldown = Duration(seconds: 5);

/// Owns the bell and the burst.
class Nudges {
  /// [check] asks LeetCode now; [onChange] paints the study strip again.
  new(this.deps, this.run, {required this.check, required this.onChange});

  /// What the lock is given.
  final LockDeps deps;

  /// This run; a ring after it closed does nothing.
  final RunState run;

  /// Asks for a check.
  final void Function() check;

  /// Called when [verifying] changed by itself.
  final void Function() onChange;

  NudgeServer? _server;
  Duration? _lastBurst;

  /// Tells the jobs of a burst that ended from those of the next.
  int _burst = 0;

  /// Whether a ring started a burst that has not credited or run out yet.
  bool verifying = false;

  /// Whether the bell could not open: solves wait for the regular check.
  bool down = false;

  /// The port it listens on, or null.
  int? get port => _server?.port;

  /// Opens the bell, if the lock is given a port for it.
  Future<void> start() async {
    if (deps.nudgePort case final wanted?) {
      final server = _server = NudgeServer(ring, port: wanted);
      down = !await server.start();
      // Stopped while it was opening.
      if (_server == null) await server.stop();
    }
  }

  /// One ring.
  void ring() {
    if (run.closed) return;
    final now = deps.uptime();
    if (_lastBurst case final last? when now - last < nudgeCooldown) return;
    _lastBurst = now;
    guardLog('browser nudge: checking LeetCode now');
    check();
    final burst = ++_burst;
    void later(Duration delay, void Function() body) => deps.after(delay, () {
      if (burst == _burst) body();
    });
    for (final delay in nudgeRetries) {
      later(delay, check);
    }
    later(nudgeRetries.last + nudgeGrace, () {
      verifying = false;
      onChange();
    });
    verifying = true;
    onChange();
  }

  /// The credit it was waiting for landed. The caller paints.
  void endBurst() {
    _burst++;
    verifying = false;
  }

  /// Closes the port and drops the burst. Safe to call twice.
  Future<void> stop() async {
    endBurst();
    final server = _server;
    _server = null;
    await server?.stop();
  }
}
