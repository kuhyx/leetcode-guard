import 'dart:io';

import 'package:leetcode_guard/guard/delayed_seen.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('reads and writes the record like Python', () {
    catchLog();
    for (final row in golden('delayed_seen').cast<Map<String, dynamic>>()) {
      final home = tempHome();
      final path = home.data('seen.json');
      if (row['text'] case final String text) put(path, text);
      final found = readSeen(path);
      expect({
        for (final MapEntry(:key, :value) in found.entries) key: value.toJson(),
      }, row['read']);
      writeSeen(found, path);
      expect(File(path).readAsStringSync(), row['written']);
    }
  });

  test('a body runs under the lock, and not without it', () async {
    final log = catchLog();
    final home = tempHome();
    final path = home.data('seen.json');
    final lock = home.data('seen.lock');
    expect(
      await lockedSeen(path, () async => FileLock.tryTake(lock) == null),
      isTrue,
    );
    final held = FileLock.tryTake(lock)!;
    final refused = await lockedSeen(
      path,
      () async => true,
      timing: LockTiming(timeout: Duration.zero, sleep: (_) async {}),
    );
    held.release();
    expect(refused, isNull);
    expect(log, hasLength(1));
    // A path with no suffix gets one.
    expect(await lockedSeen(home.data('bare'), () async => 1), 1);
    expect(File(home.data('bare.lock')).existsSync(), isTrue);
  });
}
