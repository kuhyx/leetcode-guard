/// The coach's log of one problem on one day: a file
/// `<YYYY-MM-DD>-<slug>.jsonl` with one event a line
/// (`leetcode_coach/session_log.py`).
///
/// `coach_log.dart` and the phone read the same files, so a new kind of fact
/// is a field on an event there already is, and a new event name comes in
/// one commit with its reader. A file can hold several sessions of the app,
/// each from its `session_start` on. A line goes out in one write at the end
/// of the file, so the coach and a hook cannot mix theirs.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/coach/fetch_problem.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/error_report.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// The environment variable that names the running session's file.
const sessionLogVariable = 'LEETCODE_COACH_LOG';

/// The one that moves the folder of all session files.
const sessionsFolderVariable = 'LEETCODE_COACH_SESSIONS_DIR';

/// The one that holds the cluster of the running session.
const clusterVariable = 'LEETCODE_COACH_CLUSTER';

/// The names an event can have. `review` carries a `cause` (and a `module`
/// for `missing-idea`), `skeleton` a `unit`.
const sessionEvents = {
  'req',
  'req_check',
  'code',
  'rung',
  'reveal',
  'postmortem',
  'retest',
  'session_start',
  'grade',
  'chat',
  'session_end',
  'review',
  'skeleton',
};

const _mode = 0x1a4; // 0644

/// The slug in [problem], or a copy of it that is safe as a file name.
String problemSlug(String problem) {
  try {
    return slugFrom(problem);
  } on FormatException catch (error) {
    guardLog('${error.message}; naming the log after a sanitised copy');
    final safe = problem
        // Python lowers a dotted capital I to two characters, Dart to one.
        .replaceAll('\u0130', 'i\u0307')
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return safe.isEmpty ? 'problem' : safe;
  }
}

/// Every object in the file at [path]; none while there is no file. Throws
/// what [readLines] throws when it cannot be read.
List<Json> readSession(String path) {
  if (!FileSystemEntity.isFileSync(path)) return const [];
  final events = <Json>[];
  for (final line in readLines(path)) {
    if (isBlank(line)) continue;
    try {
      if (decodeLine(line) case final Json event) events.add(event);
    } on FormatException catch (error) {
      guardLog('session log line is not JSON, skipped: ${error.message}');
    }
  }
  return events;
}

/// The last session in [events]: from its last `session_start`.
List<Json> currentSession(List<Json> events) {
  final start = events.lastIndexWhere((e) => e['event'] == 'session_start');
  return start < 0 ? events : events.sublist(start);
}

/// Whether kuhy's code has reached the coach in the last session of [path].
bool hasCode(String path) =>
    currentSession(readSession(path)).any((e) => e['event'] == 'code');

/// Where the session files are, and what every new line is stamped with.
class SessionLogs {
  /// The files in [folder], by the time of [clock]. [cluster] is written
  /// into every event, and [running] is the running session's file.
  const new(this.folder, {required this.clock, this.cluster, this.running});

  /// The files that [environment] names; [files] has the usual folder.
  factory read(
    GuardFiles files,
    Map<String, String> environment,
    DateTime Function() clock,
  ) {
    // An empty variable counts as none.
    String? value(String name) => switch (environment[name]) {
      '' => null,
      final text => text,
    };
    return SessionLogs(
      value(sessionsFolderVariable) ?? files.coachSessions,
      cluster: value(clusterVariable),
      running: value(sessionLogVariable),
      clock: clock,
    );
  }

  /// The folder of all session files.
  final String folder;

  /// The cluster this session was started for, if any.
  final String? cluster;

  /// The file of the session this program was started by, if any.
  final String? running;

  /// The time.
  final DateTime Function() clock;

  /// The file for [problem], an address or a slug, on [day] or else today.
  String path(String problem, {Day? day}) =>
      '$folder/${(day ?? Day.local(clock())).key}-${problemSlug(problem)}'
      '.jsonl';

  /// The time as events carry it, without a fraction of a second.
  String stamp() {
    final seconds = clock().millisecondsSinceEpoch ~/ 1000;
    return isoLocal(DateTime.fromMillisecondsSinceEpoch(seconds * 1000));
  }

  /// Adds [event] with [fields] to the file at [path]. Throws an
  /// [ArgumentError] for a name that is none of [sessionEvents].
  void append(String path, String event, [Json fields = const {}]) {
    if (!sessionEvents.contains(event)) {
      throw ArgumentError(
        '${pythonRepr(event)} is not a session-log event; '
        'add a field instead',
      );
    }
    final record = {
      'event': event,
      'ts': stamp(),
      'cluster': ?cluster,
      ...fields,
    };
    File(path).parent.createSync(recursive: true);
    appendLine(path, '${unicodeJson(record)}\n', mode: _mode);
  }

  /// Adds [event] to the [running] session; false when there is none.
  bool appendRunning(String event, [Json fields = const {}]) {
    final path = running;
    if (path == null) return false;
    append(path, event, fields);
    return true;
  }
}
