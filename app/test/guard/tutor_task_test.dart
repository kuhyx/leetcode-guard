import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/tutor_task.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('names and ends tasks as Python does', () {
    for (final row in golden('study_tasks').cast<Map<String, dynamic>>()) {
      final screen = PhaseScreen(
        phase: Phase.values.byName(row['phase'] as String),
        unit: row['unit'] as String,
        review: row['review'] == true
            ? const ReviewRow('/review/a/b', 2)
            : null,
      );
      final task = tutorTask(screen);
      expect(
        task == null ? null : [task.unit, task.review],
        row['task'],
        reason: '$row',
      );
      final done = [
        for (final review in [false, true])
          for (final status in [
            null,
            DueStatus.due,
            DueStatus.clear,
            DueStatus.unknown,
          ])
            taskDone(
              (unit: 'u', review: review),
              screen,
              status == null ? null : DueRead(status),
            ),
      ];
      expect(done, row['done'], reason: '$row');
    }
  });
}
