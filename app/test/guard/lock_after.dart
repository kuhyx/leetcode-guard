import 'package:leetcode_guard/guard/launch_watch.dart';

/// A clock that only moves when told: what was scheduled with [after] runs in
/// the order of its time.
class Later {
  Duration now = Duration.zero;
  final List<(Duration, void Function())> jobs = [];

  After get after =>
      (delay, body) => jobs.add((now + delay, body));

  /// Lets [by] pass, running what falls due.
  Future<void> pass([Duration by = Duration.zero]) async {
    final end = now + by;
    await pumpEvents();
    while (true) {
      var next = -1;
      for (var i = 0; i < jobs.length; i++) {
        if (jobs[i].$1 <= end && (next < 0 || jobs[i].$1 < jobs[next].$1)) {
          next = i;
        }
      }
      if (next < 0) break;
      final (at, body) = jobs.removeAt(next);
      now = at;
      body();
      await pumpEvents();
    }
    now = end;
  }
}

/// Lets every pending future finish.
Future<void> pumpEvents() => Future<void>.delayed(Duration.zero);
