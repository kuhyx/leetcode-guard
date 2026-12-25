import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/launch_watch.dart';
import 'package:test/test.dart';

import 'golden.dart';

class _Fake implements Child {
  new(this.answers);

  final List<int?> answers;

  @override
  bool get watchable => true;

  @override
  int? poll() =>
      answers.isEmpty ? throw StateError('gone') : answers.removeAt(0);
}

void main() {
  /// Runs the watch to its end and gives the delays and failures.
  (bool, int, List<int>) watch(Child? child) {
    final due = <void Function()>[];
    final failures = <int>[];
    var ticks = 0;
    final started = watchExit(
      (delay, body) {
        expect(delay, watchInterval);
        due.add(body);
      },
      child,
      failures.add,
    );
    while (due.isNotEmpty) {
      ticks++;
      due.removeLast()();
    }
    return (started, ticks, failures);
  }

  test('reports only an exit that is not 0', () {
    final failed = watch(_Fake([null, null, 1]));
    expect(failed.$1, isTrue);
    expect(failed.$2, 3);
    expect(failed.$3, [1]);
    expect(watch(_Fake([0])).$3, isEmpty);
    expect(watch(_Fake([-9])).$3, [-9]);
  });

  test('watches nothing that cannot be asked', () {
    expect(watch(null).$1, isFalse);
    expect(watch(Child()).$1, isFalse);
  });

  test('stops and logs when asking fails', () {
    final log = catchLog();
    final gone = watch(_Fake([null]));
    expect(gone.$2, 2);
    expect(gone.$3, isEmpty);
    expect(log.single, contains('no longer watching'));
  });
}
