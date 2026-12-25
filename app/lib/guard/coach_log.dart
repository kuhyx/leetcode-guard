/// The coach's session logs for the Coach tab (`_coach_log.py`).
///
/// One JSONL file per problem. A JSON line of an unknown shape is skipped and
/// counted. "Cannot read" is null, never an empty list.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/coach_grades.dart';
import 'package:leetcode_guard/guard/coach_view.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

const _events = {
  'req', 'req_check', 'code', 'rung', 'reveal', 'postmortem', 'retest', //
  'session_start', 'grade', 'chat', 'session_end', 'review', 'skeleton',
};
const _rungs = ['H0', 'H1', 'H2', 'H3'];

/// Whether [value] is one of [allowed]. A list or an object makes Python raise
/// there, which leaves the whole section unknown, so this throws too.
bool _oneOf(Object? value, Set<String> allowed) {
  if (value is List || value is Map) {
    throw FormatException('unhashable value in a session line', value);
  }
  return allowed.contains(value);
}

bool _wellFormed(Json event) {
  final kind = event['event'];
  if (!_oneOf(kind, _events)) return false;
  return switch (kind) {
    'req_check' => _oneOf(event['verdict'], {
      'pass',
      'incomplete',
      'unverified',
    }),
    'rung' => _rungs.contains(event['rung']),
    'grade' => switch (event['step']) {
      final int step when step >= 1 && step <= 5 => _oneOf(event['grade'], {
        'pass',
        'partial',
        'fail',
      }),
      _ => false,
    },
    'chat' => _oneOf(event['role'], {'kuhy', 'coach'}),
    'session_end' => _oneOf(event['reason'], {'done', 'reveal', 'ended'}),
    _ => true,
  };
}

List<Json> _read(String path, List<String> lines) {
  final events = <Json>[];
  var skipped = 0;
  for (final (index, line) in lines.indexed) {
    if (isBlank(line)) continue;
    final Object? event;
    try {
      event = decodeLine(line);
    } on FormatException catch (error) {
      guardLog('coach session line ${index + 1} is not JSON: $error');
      continue;
    }
    if (event is Json && _wellFormed(event)) {
      events.add(event);
    } else {
      skipped++;
    }
  }
  if (skipped > 0) {
    guardLog('coach session $path: skipped $skipped unknown lines');
  }
  return events;
}

Json _summarise(String slug, String? day, List<Json> events) {
  var seenReq = false;
  bool? reqBeforeCode;
  int? maxRung;
  Object? verdict;
  String? cluster;
  for (final event in events) {
    final named = event['cluster'];
    if (cluster == null && named is String && !isBlank(named)) cluster = named;
    switch (event['event']) {
      case 'req':
        seenReq = true;
      case 'code':
        reqBeforeCode ??= seenReq;
      case 'rung':
        final rung = _rungs.indexOf(event['rung']! as String);
        if (maxRung == null || rung > maxRung) maxRung = rung;
      case 'req_check':
        verdict = event['verdict'];
    }
  }
  final (:rows, :accepted) = coachGrades(events);
  return {
    'slug': slug,
    'cluster': cluster,
    'req_before_code': reqBeforeCode,
    'max_rung': maxRung == null ? null : _rungs[maxRung],
    'revealed': events.any((e) => e['event'] == 'reveal'),
    'req_check': verdict,
    'day': day,
    'grades': rows,
    'accepted': accepted,
  };
}

/// One session file, summarised; null when it cannot be read. Throws
/// [FormatException] for a line that makes Python raise.
Json? readSession(String path) {
  final List<String> lines;
  try {
    lines = readLines(path);
  } on Exception catch (error) {
    guardLog('coach session $path is unreadable: $error');
    return null;
  }
  final (:slug, :day) = sessionName(sessionStem(path));
  return _summarise(slug, day, _read(path, lines));
}

/// The Coach tab's data; null only when reading it failed. No sessions yet is
/// a known state: no problems, and whatever [coach] says about that.
Json? readCoach(String folder, Coach coach) {
  final List<Json> problems;
  try {
    var paths = const <String>[];
    try {
      paths = sessionPaths(folder);
    } on FileSystemException catch (error) {
      // `Path.glob` finds nothing in a folder it cannot list.
      guardLog('coach sessions in $folder are not listed: $error');
    }
    problems = [for (final path in paths) ?readSession(path)];
  } on FormatException catch (error) {
    guardLog('coach sessions in $folder could not be read: $error');
    return null;
  }
  return {
    'problems': problems,
    'retests_due': _derived(() => coach.retests(folder)),
    'clusters': _derived(() => coach.clusters(folder)),
    'how_to': _derived(coach.howToBlock),
  };
}

/// The coach's own derivation, or null when it throws.
Object? _derived(Object? Function() derive) {
  try {
    return derive();
  } on Object catch (error) {
    guardLog('coach derivation failed: $error');
    return null;
  }
}
