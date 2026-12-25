import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

/// Python that takes the lock on its argument, says so and waits for a line.
const _hold = '''
import fcntl, sys
with open(sys.argv[1], "a") as handle:
    fcntl.flock(handle, fcntl.LOCK_EX)
    print("held", flush=True)
    sys.stdin.readline()
''';

/// Python that says whether it can take the lock on its argument now.
const _ask = '''
import fcntl, sys
with open(sys.argv[1], "a") as handle:
    try:
        fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        print("free")
    except BlockingIOError:
        print("taken")
''';

String _python(String path) =>
    '${Process.runSync('python3', ['-c', _ask, path]).stdout}'.trim();

Future<void> _noWait(Duration _) async {}

@Native<Int32 Function(Int32)>(symbol: 'dup')
external int _dup(int descriptor);

@Native<Int32 Function(Int32)>(symbol: 'close')
external int _close(int descriptor);

void main() {
  test('a written file is whole and only for its owner', () {
    final path = '${tempHome().home}/new/ą.json';
    writeAtomically(path, 'zażółć');
    File('$path.$pid.tmp').writeAsStringSync('left by a dead process');
    writeAtomically(path, 'two');
    expect(File(path).readAsStringSync(), 'two');
    expect(FileStat.statSync(path).modeString(), 'rw-------');
    expect(File(path).parent.listSync(), hasLength(1));
  });

  test('a file that cannot be written is an error', () {
    final home = tempHome().home;
    put('$home/file', '');
    expect(
      () => writeAtomically('$home/file/below', ''),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('Python cannot take what Dart holds', () async {
    final path = '${tempHome().home}/a.lock';
    expect(await withFileLock(path, () async => _python(path)), 'taken');
    expect(_python(path), 'free');
    final lock = FileLock.tryTake(path)!;
    expect(FileLock.tryTake(path), isNull);
    lock
      ..release()
      ..release();
    expect(_python(path), 'free');
  });

  test('Dart waits for Python, then goes without', () async {
    final path = '${tempHome().home}/a.lock';
    final python = await Process.start('python3', ['-c', _hold, path]);
    await python.stdout.transform(utf8.decoder).first;
    final log = catchLog();
    var waits = 0;
    Future<void> count(Duration _) async => waits++;
    Future<int?> take(LockTiming timing) =>
        withFileLock(path, () async => 1, timing: timing);

    expect(await take(LockTiming(sleep: count)), isNull);
    expect(waits, 40);
    expect(log.single, contains('not obtained in time'));

    Future<void> letGo(Duration _) async {
      python.stdin.writeln();
      await python.exitCode;
    }

    expect(await take(LockTiming(sleep: letGo)), 1);
  });

  test('an error in the body gives the lock back', () async {
    final path = '${tempHome().home}/a.lock';
    await expectLater(
      withFileLock<int>(path, () => throw StateError('body')),
      throwsStateError,
    );
    expect(await withFileLock(path, () async => 1), 1);
  });

  test('a lock that cannot be opened is a skipped write', () async {
    final home = tempHome().home;
    final log = catchLog();
    Future<int?> take() => withFileLock(
      home,
      () async => 1,
      timing: const LockTiming(sleep: _noWait),
    );
    expect(await take(), isNull);
    expect(log.single, contains('cannot open the lock'));
  });

  test('a released lock is free while a starting program has a copy', () {
    final home = Directory.systemTemp.createTempSync('lg_lock_copy');
    addTearDown(() => home.deleteSync(recursive: true));
    final path = '${home.path}/own.lock';
    final lock = FileLock.tryTake(path)!;
    final copy = _dup(int.parse(lock.heldFile.split('/').last));
    addTearDown(() => _close(copy));
    expect(FileLock.tryTake(path), isNull);
    lock.release();
    final next = FileLock.tryTake(path);
    expect(next, isNotNull);
    next!.release();
  });
}
