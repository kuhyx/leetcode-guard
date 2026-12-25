/// What the relay's threads waited on (`threading.Event` and
/// `threading.Condition` of `leetcode_coach/relay/`), as futures.
library;

import 'dart:async';

/// A `threading.Event` that is only ever set.
class StopSignal {
  final Completer<void> _set = Completer<void>();

  /// Whether [set] was called.
  bool get isSet => _set.isCompleted;

  /// Completes when [set] is called.
  Future<void> get whenSet => _set.future;

  /// Tells every waiter.
  void set() {
    if (!isSet) _set.complete();
  }

  /// Returns after [time], or as soon as the signal is set.
  Future<void> wait(Duration time) =>
      isSet ? Future<void>.value() : completedWithin(whenSet, time);
}

/// The `notify_all` / `wait(timeout)` half of a `threading.Condition`; one
/// isolate needs no lock around it.
class Wakeup {
  Completer<void>? _waiting;

  /// Ends every [wait] that is pending now.
  void notify() {
    _waiting?.complete();
    _waiting = null;
  }

  /// Returns after [time], or at the next [notify].
  Future<void> wait(Duration time) =>
      completedWithin((_waiting ??= Completer<void>()).future, time);
}

/// Waits for [future], but no longer than [time]; leaves no timer behind.
Future<void> completedWithin(Future<void> future, Duration time) {
  final done = Completer<void>();
  final timer = Timer(time, () {
    if (!done.isCompleted) done.complete();
  });
  unawaited(
    future.then((_) {
      timer.cancel();
      if (!done.isCompleted) done.complete();
    }),
  );
  return done.future;
}

/// [seconds] as a [Duration].
Duration durationOfSeconds(double seconds) =>
    Duration(microseconds: (seconds * 1000000).round());
