import 'package:leetcode_guard/guard/lock_carrot.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'lock_after.dart';
import 'lock_fakes.dart';

void main() {
  final morning = DateTime(2026, 12, 24, 8);

  test('the hours as in Python', () {
    for (final row in golden('session_carrot').cast<Map<String, dynamic>>()) {
      final at = DateTime(2026, 12, 24, row['hour'] as int, 59, 59);
      expect(inCarrotWindow(at), row['look'], reason: '$row');
    }
  });

  test('a file that lands late stands the lock down once', () async {
    final log = catchLog();
    final later = Later();
    final answers = <Object?>[null, StateError('half written'), 'a session'];
    final reasons = <String>[];
    Carrot(
      fakeDeps(later: later, now: () => morning),
      RunState(demo: false, started: Duration.zero),
      onReason: reasons.add,
      defer: (now) async {
        expect(now, morning);
        final answer = answers.removeAt(0);
        return answer is String? ? answer : throw answer as StateError;
      },
    ).start();
    await later.pass(const Duration(seconds: 44));
    expect(reasons, isEmpty);
    expect(log.single, contains('half written'));
    await later.pass(const Duration(minutes: 5));
    expect(reasons, ['a session']);
    expect(answers, isEmpty);
  });

  test('not outside the hours, in a demo, or after the end', () async {
    final later = Later();
    Future<String?> never(DateTime now) => throw StateError('read');
    final log = catchLog();
    for (final (demo, closed, hour) in [
      (true, false, 8),
      (false, true, 8),
      (false, false, 12),
    ]) {
      Carrot(
        fakeDeps(later: later, now: () => DateTime(2026, 12, 24, hour)),
        RunState(demo: demo, started: Duration.zero)..closed = closed,
        onReason: (_) => fail('no reason'),
        defer: never,
      ).start();
    }
    await later.pass(const Duration(minutes: 1));
    expect(log, isEmpty);
  });

  test('the real reader finds no file', () async {
    final later = Later();
    final carrot = Carrot(
      fakeDeps(later: later, now: () => morning),
      RunState(demo: false, started: Duration.zero),
      onReason: (_) => fail('no reason'),
    )..start();
    await later.pass(const Duration(seconds: 20));
    carrot.stop();
    await later.pass(const Duration(minutes: 1));
    expect(later.jobs, isEmpty);
  });
}
