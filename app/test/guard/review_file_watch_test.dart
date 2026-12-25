import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/review_file_watch.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  late GuardFiles home;
  late String due;
  var now = Duration.zero;

  setUp(() {
    home = tempHome();
    due = '${home.tutor}/review_due.json';
    now = Duration.zero;
  });

  /// One step, a second after the last.
  bool later(DueFileWatch watch) {
    now += watchStep;
    return watch.step();
  }

  DueFileWatch watching() => DueFileWatch(home, () => true, clock: () => now);

  test('answers a change once, the file coming and going too', () {
    final watch = watching();
    expect(later(watch), isFalse);
    put(due, 'a');
    expect(later(watch), isTrue);
    expect(later(watch), isFalse);
    // The same size, put there by a rename as the tutor does.
    put('$due.tmp', 'b');
    File('$due.tmp').renameSync(due);
    expect(later(watch), isTrue);
    File(due).deleteSync();
    expect(later(watch), isTrue);
  });

  test('looks at most once a second', () {
    final watch = watching();
    expect(watch.step(), isFalse);
    put(due, 'a');
    now += const Duration(milliseconds: 999);
    expect(watch.step(), isFalse);
    now += const Duration(milliseconds: 1);
    expect(watch.step(), isTrue);
  });

  test('starts over after a time of not mattering', () {
    var active = true;
    final watch = DueFileWatch(home, () => active, clock: () => now);
    later(watch);
    active = false;
    put(due, 'a');
    expect(later(watch), isFalse);
    active = true;
    expect(later(watch), isFalse);
  });

  test('has its own clock', () {
    final watch = DueFileWatch(home, () => true);
    expect(watch.step(), isFalse);
    expect(watch.step(), isFalse);
  });

  test('tells a missing file from one that cannot be asked', () {
    final log = catchLog();
    expect(fileSignature(due), isNull);
    put(due, 'abc');
    expect(fileSignature(due)!.$2, 3);
    expect(
      () => fileSignature('$due/below'),
      throwsA(isA<FileSystemException>()),
    );

    final watch = DueFileWatch(
      home,
      () => true,
      clock: () => now,
      signature: (path) => throw const FileSystemException('no'),
    );
    expect(later(watch), isFalse);
    expect(later(watch), isFalse);
    expect(log.single, contains('cannot be stat-ed'));
  });

  test('survives any failure and logs it once', () {
    final log = catchLog();
    final watch = DueFileWatch(home, () => throw StateError('broken'));
    expect(watch.step(), isFalse);
    expect(watch.step(), isFalse);
    expect(log.single, contains('the review file watch failed'));
  });
}
