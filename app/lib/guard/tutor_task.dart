/// What a press sent the user to the tutor for, and when the screen proves it
/// done (`_tutor_task.py`).
library;

import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/view_phase.dart';

/// The task [screen] shows; null for the rework chat, which has no end.
TutorTask? tutorTask(PhaseScreen screen) {
  if (screen.phase == Phase.theory) return (unit: screen.unit, review: false);
  if (screen.review != null) return (unit: screen.unit, review: true);
  return null;
}

/// Whether [screen] and the due cards [due] prove [task] done.
///
/// The step inside a unit is not an end: its button leads to the next one.
/// [Phase.none] is what an unreadable phase looks like, so it proves nothing.
bool taskDone(TutorTask task, PhaseScreen screen, DueRead? due) {
  if (task.review) return due?.status == DueStatus.clear;
  return screen.phase == Phase.solve ||
      (screen.phase == Phase.theory && screen.unit != task.unit);
}
