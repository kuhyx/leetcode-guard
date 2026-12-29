import 'dart:io';

import 'package:leetcode_guard/guard/solve_steps.dart';
import 'package:leetcode_guard/guard/step_file.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('no step is over 15 minutes, however many sittings', () {
    expect(maxStepMinutes, 15);
    for (final difficulty in ['Easy', 'Medium', 'Hard', '']) {
      for (var done = 0; done < 30; done++) {
        final steps = solveSteps(difficulty, done: done);
        expect(steps.length, greaterThan(done), reason: 'one is always next');
        for (final step in steps) {
          expect(step.minutes, inInclusiveRange(1, maxStepMinutes));
          expect(step.title.split(' ').length, inInclusiveRange(2, 8));
        }
      }
    }
  });

  test('a harder problem gets numbered sittings, not longer ones', () {
    final easy = solveSteps('Easy');
    final medium = solveSteps('Medium');
    final hard = solveSteps('Hard');
    expect(easy, hasLength(7));
    expect(medium, hasLength(10));
    expect(hard, hasLength(13));
    expect(easy[1].title, 'Find the idea');
    expect(medium[2].title, 'Find the idea, 2 of 2');
    expect(solveSteps('').length, medium.length);
    expect(solveSteps('Easy', done: 8).last.title, 'Fix and submit, again 2');
  });

  test('ticks are kept per problem, in a file', () {
    final folder = Directory.systemTemp.createTempSync('steps');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/sub/solve_steps.json';
    FileStepTicks(path)
      ..keep('two-sum', 3)
      ..keep('other', 1)
      ..keep('other', 0);
    final again = FileStepTicks(path);
    expect((again.of('two-sum'), again.of('other')), (3, 0));
  });

  test('a broken or unwritable file costs the ticks, never the lock', () {
    final log = catchLog();
    final folder = Directory.systemTemp.createTempSync('steps');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/solve_steps.json';
    File(path).writeAsStringSync('{not json');
    expect(FileStepTicks(path).of('two-sum'), 0);
    File(path).writeAsStringSync('{"two-sum": "3", "x": 2}');
    final read = FileStepTicks(path);
    expect((read.of('two-sum'), read.of('x')), (0, 2));
    final blocked = FileStepTicks('$path/under-a-file.json')..keep('x', 1);
    expect(blocked.of('x'), 1);
    expect(log, isNotEmpty);
  });
}
