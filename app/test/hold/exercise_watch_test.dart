import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/hold/exercise_watch.dart';

void main() {
  late ExerciseWatch watch;
  late int changes;
  setUp(() {
    changes = 0;
    watch = ExerciseWatch()..addListener(() => changes++);
  });

  test('the first reply is the starting point, not a solve', () {
    watch
      ..answered({'1', '2'})
      ..answered({'1', '2'});
    expect((watch.solved, changes), (false, 0));
  });

  test('"could not say" is neither a start nor a solve', () {
    watch
      ..answered(null)
      ..answered({'1'});
    expect(watch.solved, isFalse);
  });

  test('a new solve is told once', () {
    watch
      ..answered({'1'})
      ..answered({'1', '2'})
      ..answered({'1', '2', '3'});
    expect((watch.solved, changes), (true, 1));
  });
}
