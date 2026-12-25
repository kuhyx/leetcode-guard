/// What the session files say about one problem, and the event that is
/// written without a session (`leetcode_coach/progress.py`).
///
/// The due re-tests and the cluster counts are in `coach_real.dart`; this is
/// the rest, which the commands of the coach need.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/error_report.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// Started, the day of the solve, and the re-tests done.
typedef ProblemHistory = ({bool started, Day? solved, int retests});

const _mode = 0x1a4; // 0644

/// The days and events of [slug] over all its files, the oldest file first.
List<({Day day, String event})> _events(String folder, String slug) {
  if (!FileSystemEntity.isDirectorySync(folder)) return const [];
  final found = <({Day day, String event})>[];
  for (final path in sessionPaths(folder)) {
    final (slug: name, day: written) = sessionName(sessionStem(path));
    if (written == null || name != slug) continue;
    final day = Day.parse(written)!;
    try {
      for (final record in readSession(path)) {
        if (record['event'] case final String event) {
          found.add((day: day, event: event));
        }
      }
    } on Exception catch (error) {
      guardLog('coach session $path is unreadable: $error');
    }
  }
  return found;
}

/// Where [slug] stands, by the files in [folder].
ProblemHistory problemHistory(String folder, String slug) {
  final seen = <String>{};
  Day? solved;
  var retests = 0;
  for (final (:day, :event) in _events(folder, slug)) {
    seen.add(event);
    if (event == 'retest') retests++;
    if (seen.contains('review') || seen.containsAll(['code', 'postmortem'])) {
      solved ??= day;
    }
  }
  return (
    started: seen.contains('code') || seen.contains('review'),
    solved: solved,
    retests: retests,
  );
}

/// How many [kind] events [slug] has over all its files in [folder].
int countEvents(String folder, String slug, String kind) =>
    _events(folder, slug).where((entry) => entry.event == kind).length;

/// The first of [problems] with no `code` event that is not [accepted].
Future<String?> nextNew(
  String folder,
  List<Json> problems,
  Future<bool> Function(String slug) accepted,
) async {
  for (final problem in problems) {
    final slug = pythonStr(problem['slug']);
    if (!problemHistory(folder, slug).started && !await accepted(slug)) {
      return slug;
    }
  }
  return null;
}

/// Adds [event], stamped with the time, to today's file of [slug].
void appendEvent(SessionLogs logs, String slug, Json event) {
  Directory(logs.folder).createSync(recursive: true);
  final today = Day.local(logs.clock()).key;
  appendLine(
    '${logs.folder}/$today-$slug.jsonl',
    '${unicodeJson({...event, 'ts': logs.stamp()})}\n',
    mode: _mode,
  );
}
