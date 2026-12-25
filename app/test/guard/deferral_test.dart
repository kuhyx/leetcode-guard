import 'package:leetcode_guard/guard/deferral.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  final now = DateTime(2026, 12, 24, 9, 30);

  test('a morning session holds the lock back as in Python', () async {
    catchLog();
    final path = tempHome().wakeAlarm('morning_session.json');
    for (final row in golden('deferral_morning').cast<Json>()) {
      put(path, row['file']! as String);
      final why = await deferForMorning(path, key: goldenKey, clock: () => now);
      expect(why, row['why'], reason: '${row['file']}');
    }
  });

  test('a night lockdown holds the lock back as in Python', () {
    catchLog();
    final path = tempHome().data('stamp');
    for (final row in golden('deferral_night').cast<Json>()) {
      final [day, hour, minute] = (row['locked']! as List).cast<int>();
      final locked = DateTime(2026, 12, day, hour, minute);
      put(path, '${locked.millisecondsSinceEpoch ~/ 1000}\n');
      expect(
        deferForNight(DateTime(2026, 12, 24, 22), path: path),
        row['why'],
        reason: '$locked',
      );
    }
  });

  test('no file, a broken file or no key is no reason', () async {
    final log = catchLog();
    final path = tempHome().data('stamp');
    expect(deferForNight(now, path: path), isNull);
    expect(await deferForMorning(path, key: null, clock: () => now), isNull);
    expect(log, isEmpty);
    put(path, 'tonight');
    expect(deferForNight(now, path: path), isNull);
    expect(log.single, contains('cannot use the night lockdown stamp'));
    put(path, golden('deferral_morning').cast<Json>().first['file']!);
    expect(await deferForMorning(path, key: null, clock: () => now), isNull);
  });

  test('a new PC waits for the file of today, in the morning only', () async {
    final log = catchLog();
    final path = tempHome().wakeAlarm('morning_session.json');
    final file = golden('deferral_morning').cast<Json>().first['file']!;
    var slept = 0;
    Future<String?> ask(DateTime at, {int? writtenAfter}) => deferForMorning(
      path,
      key: goldenKey,
      clock: () => at,
      wait: true,
      sleep: (_) async {
        if (++slept == writtenAfter) put(path, file);
      },
    );
    expect(await ask(DateTime(2026, 12, 24, 11)), isNull);
    expect(slept, 0);
    expect(await ask(now), isNull);
    expect(slept, 36);
    expect(log.single, contains('after 180s'));
    slept = 0;
    expect(await ask(now, writtenAfter: 2), contains('no gate until 23:15'));
    expect(slept, 2);
  });
}
