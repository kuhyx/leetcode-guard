/// The one paced serial lane both transports feed
/// (`leetcode_coach/relay/lane.py`, DOCS-coach-relay.md 1).
///
/// FIFO by arrival; one request runs at a time and none overtakes an earlier
/// one. At most one request *starts* every `pace` seconds, desktop and phone
/// together. A request arriving while `maxQueue` already wait is answered
/// `rate_limited` and never runs.
///
/// Every result goes into the done-map before any listener hears of it, so a
/// client that resends a rid is re-answered, never re-run.
library;

import 'dart:collection';

import 'package:leetcode_guard/guard/coach/relay_done.dart';
import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:leetcode_guard/guard/coach/relay_stop.dart';
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;

/// The seconds between two starts.
const double paceS = 3;

/// How many requests may wait.
const int maxQueued = 5;

/// Runs one request and gives its result.
typedef Handle = Future<Map<String, Object?>> Function(Request request);

/// Queue, pacing and the worker loop around one request handler.
class Lane {
  /// Binds the handler; nothing runs until [run].
  new(
    this._handle,
    this.done, {
    required int Function() clockMs,
    double Function()? monotonic,
    this.pace = paceS,
    this.maxQueue = maxQueued,
  }) : _clock = clockMs,
       _monotonic = monotonic ?? _sinceStart();

  static double Function() _sinceStart() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMicroseconds / 1e6;
  }

  final Handle _handle;

  /// The finished requests.
  final DoneMap done;

  final int Function() _clock;
  final double Function() _monotonic;

  /// The seconds between two starts.
  final double pace;

  /// How many requests may wait.
  final int maxQueue;

  final Queue<Request> _queue = Queue<Request>();
  final Wakeup _wake = Wakeup();
  double _lastStart = double.negativeInfinity;
  bool _running = false;

  /// The rid that runs now.
  String? busy;

  /// Told every finished request that ran.
  final List<void Function(Request, Map<String, Object?>)> onResult = [];

  /// Told the running rid, and null when it is done.
  final List<void Function(String?)> onBusy = [];

  /// Unix ms, by the relay's clock.
  int now() => _clock();

  bool _waiting(String rid) => rid == busy || _queue.any((r) => r.rid == rid);

  /// Whether [rid] is queued, running or finished.
  bool known(String rid) => _waiting(rid) || done.get(rid) != null;

  /// The finished result of [rid], or null while it waits or runs.
  Map<String, Object?>? result(String rid) => done.get(rid)?.result;

  /// Stores a result that never ran (`bad_request`, `rate_limited`).
  void finish(String rid, String transport, Map<String, Object?> result) =>
      done.put(rid, transport, result);

  /// Queues [req]; its result now if it is already known, else null.
  Map<String, Object?>? submit(Request req) {
    if (done.get(req.rid) case final known?) return known.result;
    if (_waiting(req.rid)) return null;
    if (_queue.length >= maxQueue) {
      final result = failureResult(
        'rate_limited',
        'The PC is busy with earlier requests; send again shortly.',
        at: _clock(),
        retry: true,
        extra: {'retry_after_ms': (pace * 1000 * _queue.length).toInt()},
      );
      finish(req.rid, req.transport, result);
      return result;
    }
    _queue.add(req);
    _wake.notify();
    return null;
  }

  /// The next request once its start slot has come; null when stopping.
  Future<Request?> _next(StopSignal signal) async {
    while (!signal.isSet) {
      if (_queue.isEmpty) {
        await _wake.wait(const Duration(milliseconds: 500));
        continue;
      }
      final delay = _lastStart + pace - _monotonic();
      if (delay > 0) {
        await _wake.wait(durationOfSeconds(delay));
        continue;
      }
      _lastStart = _monotonic();
      final req = _queue.removeFirst();
      busy = req.rid;
      return req;
    }
    return null;
  }

  Future<Map<String, Object?>> _runOne(Request req) async {
    try {
      return await _handle(req);
      // A crash of one request must not end the lane.
    } on Object catch (error, stack) {
      // The trace goes to the journal only; kuhy sees one line.
      guardLog('request ${req.rid} (${req.kind}) crashed: $error\n$stack');
      return failureResult(
        'worker_error',
        "The coach hit an internal error; see the relay's journal.",
        at: _clock(),
      );
    }
  }

  void _tell(String? rid) {
    for (final listener in onBusy) {
      listener(rid);
    }
  }

  /// Runs requests until [signal] is set; a request already running finishes.
  ///
  /// [StateError] when the lane already runs: a second loop would run requests
  /// beside each other.
  Future<void> run(StopSignal signal) async {
    if (_running) throw StateError('the lane already runs');
    _running = true;
    try {
      for (
        var req = await _next(signal);
        req != null;
        req = await _next(signal)
      ) {
        _tell(req.rid);
        final result = await _runOne(req);
        done.put(req.rid, req.transport, result);
        busy = null;
        _tell(null);
        for (final listener in onResult) {
          listener(req, result);
        }
      }
    } finally {
      _running = false;
    }
  }

  /// Wakes the worker so it notices its stop signal at once.
  void stop() => _wake.notify();
}
