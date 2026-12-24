import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/off_days.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('every shape of the day lists means what it means in Python', () {
    final log = catchLog();
    for (final (n, row) in golden('off_days').indexed) {
      final given = row as Map<String, dynamic>;
      final files = tempHome();
      for (final (list, path) in [
        ('free', files.freeDays),
        ('sick', files.sickDays),
        ('focus', files.focusProjects),
      ]) {
        if (given[list] case final Object json) put(path, json);
      }
      final off = OffDays.read(files);
      for (final answer in given['answers'] as List) {
        final [day, free, leetcode, alarm, focus] = answer as List;
        final on = Day.parse(day as String)!;
        expect(
          [
            off.isFree(on),
            off.isSick(on, Locker.leetcode),
            off.isSick(on, Locker.alarm),
            off.focusProject(on),
            off.standsDown(on),
          ],
          [free, leetcode, alarm, focus, leetcode == true || focus != null],
          reason: 'case $n, $day',
        );
      }
    }
    for (final word in [
      'overlap',
      'bad project',
      'bad record',
      'bad keep list',
      'no JSON object',
    ]) {
      expect(log, contains(contains(word)));
    }
  });

  test('a file that is no JSON is told, and has no days', () {
    final log = catchLog();
    final files = tempHome();
    put(files.freeDays, '{');
    expect(OffDays.read(files).isFree(Day(2026, 12, 1)), isFalse);
    expect(log.single, startsWith('cannot read ${files.freeDays}'));
  });

  test('the focus project may live in a folder of its own', () {
    final files = GuardFiles.real({'HOME': '/h', 'FOCUS_PROJECT_DATA': '/f'});
    expect(files.focusProjects, '/f/projects.json');
    expect(files.ledger, '/h/.local/share/leetcode_guard/ledger.json');
    expect(GuardFiles.real().home, isNotEmpty);
  });
}
