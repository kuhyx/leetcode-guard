/// Watches the tutor's launcher until it ends and reports a failure
/// (`_launch_watch.py`). A launcher that fails after a while would otherwise
/// leave the grab released with no window.
library;

import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// Runs [body] after [delay]; the window passes a `Timer`.
typedef After = void Function(Duration delay, void Function() body);

/// How often the exit is asked for.
const watchInterval = Duration(milliseconds: 250);

/// Asks [child] until it ends; calls [onFailure] with a status that is not 0.
///
/// No deadline: the real launcher may take 100 s to fail. Says whether a
/// watch was started.
bool watchExit(After after, Child? child, void Function(int) onFailure) {
  if (child == null || !child.watchable) return false;
  void tick() {
    final int? status;
    try {
      status = child.poll();
    } on Object catch (error, trace) {
      guardLog(
        'could not poll the launcher; no longer watching: $error\n$trace',
      );
      return;
    }
    if (status == null) {
      after(watchInterval, tick);
    } else if (status != 0) {
      onFailure(status);
    }
  }

  after(watchInterval, tick);
  return true;
}
