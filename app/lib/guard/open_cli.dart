/// Opens the lock's first action, for a surface that is not a lock
/// (`open_cli.py`): the tutor while a module is still to be learnt, else the
/// first suggested problem.
///
/// Reads only the disk, so a click never counts against LeetCode's rate limit.
library;

import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/status.dart';
import 'package:leetcode_guard/guard/view_phase.dart';

/// The exit code: 0 once a browser or the tutor was started, else 1. It is
/// the whole answer, as the caller discards what is printed.
Future<int> openCli({
  required GuardFiles files,
  required OrderPaths paths,
  required HmacKey? key,
  required DateTime now,
  Launcher spawn = startInOwnSession,
  Which which = findProgram,
  Map<String, String>? environment,
}) async {
  final snapshot = await gatherStatus(
    files: files,
    paths: paths,
    key: key,
    now: now,
    limit: 1,
  );
  if (learnRoute(snapshot.unit.view) case final route?) {
    final opened = await launchTutor(
      route,
      files,
      spawn: spawn,
      which: which,
      environment: environment,
    );
    if (opened.ok) return 0;
    guardLog(
      'the tutor did not open $route (${opened.reason}): opening the first '
      'problem instead',
    );
  }
  final suggestions = snapshot.pool.suggestions;
  if (suggestions.isEmpty) {
    guardLog('no suggested problem in the cached pool: nothing to open');
    return 1;
  }
  final opened = await launch(
    suggestions.first.url,
    spawn: spawn,
    which: which,
  );
  return opened.ok ? 0 : 1;
}
