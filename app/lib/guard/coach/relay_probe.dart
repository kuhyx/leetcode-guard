/// Step 4: has LeetCode seen an Accepted for this problem since it started?
/// (`leetcode_coach/relay/probe.py`).
///
/// At most once a minute: LeetCode answers a rate limit exactly like a dead
/// session, so polling harder manufactures the failure. Three answers, never
/// two: "could not check" is never "not solved".
library;

import 'package:leetcode_guard/guard/ledger.dart' show guardLog;
import 'package:leetcode_guard/guard/solve_probe.dart';

/// The seconds between two probes.
const double probeEveryS = 60;

/// An Accepted was seen.
const probeAccepted = 'accepted';

/// None was seen.
const probeNotYet = 'not_yet';

/// Could not check.
const probeUnknown = 'unknown';

/// One read of kuhy's recent accepted submissions
/// (`guard_bridge.recent_accepted`).
typedef LiveProbe = Future<SolveProbe> Function();

/// Rate-limited, three-valued Accepted check.
class AcceptedProbe {
  /// Binds the probe and the clock that spaces it.
  new(this._probe, {double Function()? monotonic, this.every = probeEveryS})
    : _monotonic = monotonic ?? _sinceStart();

  static double Function() _sinceStart() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMicroseconds / 1e6;
  }

  final LiveProbe _probe;
  final double Function() _monotonic;

  /// The seconds between two probes.
  final double every;

  double? _last;

  /// Whether a minute has passed since the last probe.
  bool due() {
    final last = _last;
    return last == null || _monotonic() - last >= every;
  }

  /// `accepted` / `not_yet` / `unknown` for [slug] since [startedMs].
  Future<String> check(String slug, int startedMs) async {
    _last = _monotonic();
    final SolveProbe answer;
    try {
      answer = await _probe();
      // Anything the probe raises is a probe we cannot believe.
    } on Object catch (error, stack) {
      guardLog('the Accepted probe failed: $error\n$stack');
      return probeUnknown;
    }
    if (!answer.usable) {
      guardLog('Accepted probe unusable: ${answer.reason}');
      return probeUnknown;
    }
    final seen = answer.submissions.any(
      (s) => s.titleSlug == slug && s.timestamp * 1000 >= startedMs,
    );
    return seen ? probeAccepted : probeNotYet;
  }
}
