/// The harvest's display-only lines, each fenced so it cannot stop a harvest.
library;

import 'package:http/http.dart' as http;
import 'package:leetcode_guard/guard/attempt_line.dart';
import 'package:leetcode_guard/guard/attempt_queries.dart';
import 'package:leetcode_guard/guard/coach_view.dart';
import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/delayed_sync.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/history_sync.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/phone_errors.dart';
import 'package:leetcode_guard/guard/phone_errors_sync.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/snapshot_push.dart';
import 'package:leetcode_guard/guard/status_timer.dart';

/// One line of the harvest's report: the label it is printed after, and
/// what writes the rest. The writer never throws.
typedef DisplayLine = ({String label, Future<String> Function() write});

/// The reason of one snapshot [push]; its error when even that fails.
Future<String> pushLine(Future<PushResult> Function() push) async {
  try {
    return (await push()).reason;
  } on Object catch (error, stack) {
    guardLog('snapshot push unavailable: $error\n$stack');
    return 'push unavailable: $error';
  }
}

/// What [line] says; `unavailable (Type)` when it throws.
///
/// The type only: a request URL with a token can ride in an error's message.
Future<String> fencedLine(String name, Future<String> Function() line) async {
  try {
    return await line();
  } on Object catch (error) {
    guardLog('$name unavailable: ${error.runtimeType}');
    return 'unavailable (${error.runtimeType})';
  }
}

/// The five jobs' lines, labelled, fenced and in the order they are printed.
List<DisplayLine> fencedLines({
  required Future<PushResult> Function() push,
  required Future<String> Function() phoneErrors,
  required Future<String> Function() attempts,
  required Future<String> Function() delayed,
  required Future<String> Function() history,
}) => [
  (label: 'snapshot', write: () => pushLine(push)),
  (label: 'phone errors', write: () => fencedLine('phone errors', phoneErrors)),
  (label: 'attempts', write: () => fencedLine('attempts line', attempts)),
  (label: 'delayed', write: () => fencedLine('delayed line', delayed)),
  (label: 'history', write: () => fencedLine('history line', history)),
];

/// The real jobs of a harvest over [files].
///
/// Each one reads [clock], [open] and its files only when it is written, so a
/// failure there costs that line alone. [network] carries the Firebase calls.
List<DisplayLine> displayLines(
  GuardFiles files, {
  required OrderPaths paths,
  required HmacKey? key,
  required Coach coach,
  required http.Client network,
  required DateTime Function() clock,
  Asker Function(GuardFiles) open = openLeetCode,
  Systemctl systemctl = runSystemctl,
  Notify notify = sendNotification,
}) => fencedLines(
  push: () => pushQuietly(
    files,
    gather: () => gatherSnapshot(
      files,
      paths: paths,
      key: key,
      coach: coach,
      now: clock(),
      open: () => open(files),
      systemctl: systemctl,
    ),
    connect: () => openSnapshotStore(files, network),
    systemctl: systemctl,
  ),
  phoneErrors: () => syncPhoneErrorsQuietly(
    phoneErrorsFile(files),
    () => fetchPhoneErrors(files, network),
    notify: notify,
  ),
  attempts: () => attemptsLine(
    files,
    key: key,
    now: clock(),
    // Signs in only when a watched tab makes it fetch.
    fetch: () {
      final asker = open(files);
      return fetchRecentSubmissions(asker.post, asker.username);
    },
    curriculum: Curriculum.load(paths.delayed.curriculum),
  ),
  delayed: () => delayedLine(
    ledgerPath: files.ledger,
    key: key,
    paths: paths.delayed,
    now: clock(),
  ),
  history: () => historyLine(files, open(files).post, now: clock(), key: key),
);
