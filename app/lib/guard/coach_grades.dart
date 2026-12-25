/// The step grades of the latest app session (`_coach_grades.py`).
///
/// A file without a `session_start` has no grades: null (unknown), never zero.
/// Step 4 is only the relay seeing an Accepted, so it is not a row.
library;

import 'package:leetcode_guard/guard/files.dart';

const _steps = {
  1: 'constraint',
  2: 'requirements',
  3: 'toolbox',
  5: 'postmortem',
};
const _acceptedStep = 4;

/// The grades by step name, and whether it was accepted, of the last session
/// in [events], which must already be well formed.
({Json? rows, bool? accepted}) coachGrades(List<Json> events) {
  final start = events.lastIndexWhere((e) => e['event'] == 'session_start');
  if (start < 0) return (rows: null, accepted: null);
  final session = [
    for (final e in events.skip(start))
      if (e['event'] == 'grade') e,
  ];
  return (
    rows: {
      for (final MapEntry(:key, :value) in _steps.entries)
        value: _row([
          for (final e in session)
            if (e['step'] == key) e,
        ]),
    },
    accepted: session.any(
      (e) => e['step'] == _acceptedStep && e['grade'] == 'pass',
    ),
  );
}

/// The last grade of one step, how many tries it took, and any force.
Json? _row(List<Json> events) {
  if (events.isEmpty) return null;
  // A force is its own event (he chose to continue), not another try.
  final tried = [
    for (final e in events)
      if (e['forced'] != true) e,
  ];
  final last = (tried.isEmpty ? events : tried).last;
  return {
    'grade': last['grade'],
    'attempts': tried.length,
    'forced': events.any((e) => e['forced'] == true),
    'via': last['via'],
  };
}
