/// The tutor's running post-mortem for the app's progress card
/// (`_postmortem_progress.py`).
///
/// Display only: the file is unsigned. It holds no clock of ours, so the
/// snapshot changes only when the stage does.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/postmortem_view.dart';

const _states = {'running', 'done', 'failed'};
const _stages = {'analysing', 'applying', 'saving'};
const _summaryKeys = ['added', 'edited', 'untaught', 'suspended', 'refused'];

/// A time written as a whole number too large for a float.
final _hugeTime = RegExp(
  r'"(?:started_at|stage_at|finished_at|estimate_s)"\s*:\s*'
  r'[1-9]\d{308,}(?![\d.eE])',
);

double? _number(Object? value) =>
    value is num && value >= 0 ? value.toDouble() : null;

Json? _summary(Object? value) => value is Json
    ? {
        for (final key in _summaryKeys)
          if (value[key] case final int count) key: count,
      }
    : null;

String? _text(Object? value, int cap) =>
    value is String ? String.fromCharCodes(value.runes.take(cap)) : null;

/// The progress under the tutor's folder [tutor]; null when no post-mortem
/// has reported any, or (logged) when the file cannot be read.
///
/// Throws [FormatException] for a time Python cannot turn into a float.
Json? readProgress(String tutor) {
  final folder = '$tutor/postmortems';
  const name = 'progress.json';
  if (FileSystemEntity.typeSync('$folder/$name') ==
      FileSystemEntityType.notFound) {
    return null;
  }
  final doc = readPostmortemJson(folder, name);
  if (doc is! Json || !_states.contains(doc['state'])) {
    guardLog('skipping $folder/$name: not a post-mortem progress file');
    return null;
  }
  // Dart decodes it as infinity; Python's `float()` raises on it.
  if (doc.values.contains(double.infinity) &&
      _hugeTime.hasMatch(File('$folder/$name').readAsStringSync())) {
    throw const FormatException('int too large to convert to float');
  }
  final rev = doc['rev'];
  final stage = doc['stage'];
  return {
    'state': doc['state'],
    'unit': _text(doc['unit'], 80),
    'rev': rev is int ? rev : null,
    'stage': _stages.contains(stage) ? stage : null,
    'started_at': _number(doc['started_at']),
    'stage_at': _number(doc['stage_at']),
    'finished_at': _number(doc['finished_at']),
    'estimate_s': _number(doc['estimate_s']),
    'summary': _summary(doc['summary']),
    'error': _text(doc['error'], 200),
  };
}
