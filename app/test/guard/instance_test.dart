import 'dart:io';

import 'package:leetcode_guard/guard/instance.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

const _askLock =
    'import fcntl,sys; '
    'fcntl.flock(open(sys.argv[1], "a+"), fcntl.LOCK_EX|fcntl.LOCK_NB)';

/// Whether Python gets the lock on [path] as `_instance.py` asks for it.
bool _pythonGets(String path) =>
    Process.runSync('python3', ['-c', _askLock, path]).exitCode == 0;

void main() {
  test(
    'the second run stands down, a Python one too, until the first ends',
    () {
      final log = catchLog();
      final path = tempHome().data('gate.lock');
      put(path, 'the id of an older run');
      final first = takeInstance(path)!;
      expect(File(path).readAsStringSync(), '$pid');
      expect(takeInstance(path), isNull);
      expect(log.single, startsWith('another leetcode-guard run'));
      expect(File(path).readAsStringSync(), '$pid');
      expect(_pythonGets(path), isFalse);
      first
        ..release()
        ..release();
      expect(_pythonGets(path), isTrue);
      takeInstance(path)!.release();
    },
  );

  test('a lock that cannot be opened is not held', () {
    final log = catchLog();
    final home = tempHome();
    Directory(home.data('gate.lock')).createSync(recursive: true);
    expect(takeInstance(home.data('gate.lock')), isNull);
    expect(log.single, startsWith('cannot take the instance lock'));
  });

  test('a lock that cannot be written is given back', () {
    final log = catchLog();
    expect(takeInstance('/dev/full'), isNull);
    expect(log.single, startsWith('cannot take the instance lock'));
    expect(_pythonGets('/dev/full'), isTrue);
  });
}
