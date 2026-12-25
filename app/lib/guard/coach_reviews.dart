/// Which flagged solves the coach has reviewed (`_coach_reviews.py`).
///
/// Display only: the log is unsigned, so nothing that decides, charges or
/// credits may use it. "Cannot check" clears nothing.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

const _causes = {
  'statement',
  'missing-idea',
  'idea-to-code',
  'debugging',
  'interruption',
};

/// Whether [event] is a `review` that names one of the causes.
bool _finished(Object? event) =>
    event is Map<String, Object?> &&
    event['event'] == 'review' &&
    _causes.contains(event['cause']);

bool _reviewed(String path) {
  final List<String> lines;
  try {
    lines = readLines(path);
  } on Exception catch (error) {
    guardLog('coach session $path is unreadable: $error');
    return false;
  }
  var found = false;
  for (final (index, line) in lines.indexed) {
    if (isBlank(line)) continue;
    try {
      found = _finished(decodeLine(line)) || found;
    } on FormatException catch (error) {
      guardLog('$path line ${index + 1} is not JSON: $error');
    }
  }
  return found;
}

/// The slugs with a finished review in [folder]; empty when that is unknown.
Set<String> reviewedSlugs(String folder) {
  if (FileSystemEntity.typeSync(folder) == FileSystemEntityType.notFound) {
    return const {};
  }
  final List<String> paths;
  try {
    paths = sessionPaths(folder);
  } on FileSystemException catch (error) {
    guardLog('coach reviews could not check $folder: $error');
    return const {};
  }
  return {
    for (final path in paths)
      // `.jsonl` alone has no suffix to Python.
      if (!path.endsWith('/.jsonl') && _reviewed(path))
        sessionName(sessionStem(path)).slug,
  };
}
