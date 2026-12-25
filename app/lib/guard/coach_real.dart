/// What the coach itself answers: the progress per cluster, the cold re-tests
/// and the commands (`leetcode_coach/progress.py` and `how_to.py` in `utils`).
///
/// The session logs are the only record, so nothing here keeps a state. A
/// problem is started by its first `code`, and solved on the first day by
/// which it has a `code` and a `postmortem`; a `review` does both. A later
/// session never moves the solve day, so it cannot reset the schedule.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/coach_view.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// Days from the solve to each cold re-test.
const _retestOffsets = [3, 10];

/// One written event and the day of its file.
typedef _Entry = ({Day day, String event});

typedef _History = ({bool started, Day? solved, int retests});

/// The coach over the cluster file at [clusters], by the calendar of [clock].
Coach realCoach(String clusters, DateTime Function() clock) {
  Map<String, List<Json>> load() => _loadClusters(clusters);
  return Coach(
    loadClusters: load,
    clusterProgress: (folder) => _clusterProgress(folder, load()),
    dueRetests: (folder) => _dueRetests(folder, Day.local(clock()), load),
    retestCommand: (slug) => 'leetcode --retest $slug',
    howTo: _howTo,
  );
}

Map<String, List<Json>> _loadClusters(String path) {
  final read = jsonDecode(File(path).readAsStringSync()) as Json;
  return {
    for (final MapEntry(:key, :value) in (read['clusters']! as Json).entries)
      key: (value! as List<Object?>).cast<Json>(),
  };
}

/// The events of the file at [path]; a line that is none is skipped.
List<String> _events(String path) {
  final List<String> lines;
  try {
    lines = readLines(path);
  } on Exception catch (error) {
    guardLog('coach session $path is unreadable: $error');
    return const [];
  }
  final events = <String>[];
  for (final line in lines) {
    if (isBlank(line)) continue;
    try {
      if (decodeLine(line) case {'event': final String event}) {
        events.add(event);
      }
    } on FormatException catch (error) {
      // A torn line is a writer that died in the middle.
      guardLog('coach session $path: a line is not JSON: $error');
    }
  }
  return events;
}

/// Every problem's events over all its files, the oldest file first.
Map<String, List<_Entry>> _read(String folder) {
  final bySlug = <String, List<_Entry>>{};
  if (!FileSystemEntity.isDirectorySync(folder)) return bySlug;
  for (final path in sessionPaths(folder)) {
    final (:slug, day: written) = sessionName(sessionStem(path));
    if (written == null) continue;
    final day = Day.parse(written)!;
    (bySlug[slug] ??= []).addAll([
      for (final event in _events(path)) (day: day, event: event),
    ]);
  }
  return bySlug;
}

_History _history(List<_Entry> entries) {
  final seen = <String>{};
  Day? solved;
  for (final (:day, :event) in entries) {
    seen.add(event);
    if (seen.contains('review') || seen.containsAll(['code', 'postmortem'])) {
      solved ??= day;
    }
  }
  return (
    started: seen.contains('code') || seen.contains('review'),
    solved: solved,
    retests: entries.where((entry) => entry.event == 'retest').length,
  );
}

/// The re-tests due by [today], the oldest due date first.
List<Json> _dueRetests(
  String folder,
  Day today,
  Map<String, List<Json>> Function() clusters,
) {
  final rows = <({String due, String slug, Json row})>[];
  for (final MapEntry(key: slug, value: entries) in _read(folder).entries) {
    final (started: _, :solved, :retests) = _history(entries);
    if (solved == null || retests >= _retestOffsets.length) continue;
    final due = solved.plus(_retestOffsets[retests]);
    if (today < due) continue;
    rows.add((
      due: due.key,
      slug: slug,
      row: {
        'slug': slug,
        'cluster': _clusterOf(slug, clusters()),
        'stage': retests + 1,
        'due': due.key,
        'solved': solved.key,
      },
    ));
  }
  rows.sort((a, b) {
    final byDay = a.due.compareTo(b.due);
    return byDay != 0 ? byDay : compareText(a.slug, b.slug);
  });
  return [for (final (due: _, slug: _, :row) in rows) row];
}

String? _clusterOf(String slug, Map<String, List<Json>> clusters) {
  for (final MapEntry(key: name, value: problems) in clusters.entries) {
    if (problems.any((problem) => problem['slug'] == slug)) return name;
  }
  return null;
}

/// Per cluster its problems, how many are started and solved, and the next.
Map<String, Json> _clusterProgress(
  String folder,
  Map<String, List<Json>> clusters,
) {
  final logs = _read(folder);
  final summary = <String, Json>{};
  for (final MapEntry(key: name, value: problems) in clusters.entries) {
    final slugs = [for (final one in problems) one['slug']! as String];
    final pasts = [for (final slug in slugs) _history(logs[slug] ?? const [])];
    final next = pasts.indexWhere((past) => !past.started);
    summary[name] = {
      'total': slugs.length,
      'started': pasts.where((past) => past.started).length,
      'solved': pasts.where((past) => past.solved != null).length,
      'next': next < 0 ? null : slugs[next],
    };
  }
  return summary;
}

/// What he can type, and the method. No line names an operation of the
/// toolbox: that would teach to skip the search.
Json _howTo(String? firstCluster) => {
  'commands': const [
    {
      'command': 'leetcode --cluster <name>',
      'meaning':
          'Serve the next problem of a concept cluster '
          '(a due re-test comes first).',
    },
    {
      'command': 'leetcode <url>',
      'meaning': 'Coach one problem, from its LeetCode URL or slug.',
    },
    {
      'command': 'leetcode due',
      'meaning': 'List the cold re-tests that are due.',
    },
    {
      'command': 'leetcode report',
      'meaning':
          'One row per session: requirements before code, hint rung, reveal.',
    },
  ],
  'steps': const [
    {
      'name': 'Constraint',
      'text': 'Turn the hard constraint into a rule for the design.',
    },
    {
      'name': 'Requirements',
      'text': 'List what the operation must do, as properties, never by name.',
    },
    {
      'name': 'Toolbox',
      'text': 'Search the toolbox for an operation with those properties.',
    },
    {
      'name': 'Post-mortem',
      'text':
          'Claude says which hint gave which requirement and makes the cards.',
    },
  ],
  'next_note':
      'The command skips problems LeetCode already shows as Accepted, '
      'so it may serve a later one than listed here.',
  'first_command': firstCluster == null
      ? null
      : 'leetcode --cluster $firstCluster',
};
