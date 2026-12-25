import 'package:leetcode_guard/guard/before_window.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/evening.dart';
import 'package:leetcode_guard/guard/exit_codes.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

final _now = DateTime(2026, 12, 24, 12);

class _Run {
  final GuardFiles home = tempHome();
  final waited = <Duration?>[];
  final out = StringBuffer();
  final err = StringBuffer();
  bool x = true;

  RunParts get parts => RunParts(
    files: home,
    paths: (
      delayed: (
        checks: '${home.home}/checks.json',
        curriculum: '${home.home}/curriculum.json',
        tutor: home.tutor,
        seen: home.data('delayed_checks_seen.json'),
      ),
      phase: home.phase,
    ),
    key: goldenKey,
    keyFile: '${home.home}/key',
    ask: () => fail('nothing before the window asks LeetCode'),
    waitForX: (timeout) async {
      waited.add(timeout);
      return x;
    },
    sync: (_) async => fail('nothing before the window syncs'),
    wasStudying: (_) => fail('nothing before the window resumes'),
    showLock: (_, _) => fail('the command line has no window'),
    clock: () => _now,
    out: out,
    err: err,
  );
}

void main() {
  late List<String> log;
  late _Run run;
  setUp(() {
    log = catchLog();
    run = _Run();
  });

  group('the wait for X', () {
    late List<Duration> slept;
    setUp(() => slept = []);

    Future<bool> wait(Duration? timeout, {required int upAfter}) {
      var looks = 0;
      return waitForXServer(
        timeout,
        probe: () => looks++ >= upAfter,
        sleep: (time) async => slept.add(time),
        display: ':0',
      );
    }

    test('says nothing when X is there', () async {
      expect(await wait(null, upAfter: 0), isTrue);
      expect(slept, isEmpty);
      expect(log, isEmpty);
    });

    test('goes on for as long as it takes, and says so', () async {
      expect(await wait(null, upAfter: 601), isTrue);
      expect(slept, List.filled(601, const Duration(seconds: 1)));
      expect(log, [
        for (final time in [300, 600])
          'no X server on :0 after $time s: still waiting, nothing is locked',
        'X server answered after 601 s; arming now',
      ]);
    });

    test('ends with its timeout', () async {
      expect(await wait(const Duration(seconds: 3), upAfter: 9), isFalse);
      expect(slept, hasLength(3));
      expect(log, ['no X server answered within 3 s']);
    });

    test('looks once when it has no time', () async {
      expect(await wait(Duration.zero, upAfter: 1), isFalse);
      expect(slept, isEmpty);
      expect(log, isEmpty);
    });

    test('names a missing DISPLAY', () async {
      var looks = 0;
      await waitForXServer(
        null,
        probe: () => looks++ > 300,
        sleep: (_) async {},
      );
      expect(log.first, startsWith('no X server on <unset> after 300 s'));
    });
  });

  group('a lock run', () {
    test('of the timer waits for X without an end', () async {
      expect(await lockBeforeWindow(run.parts, .production), exitWantsWindow);
      expect(run.waited, [null]);
    });

    test('of the demo needs X at once', () async {
      expect(await lockBeforeWindow(run.parts, .demo), exitWantsWindow);
      run.x = false;
      expect(await lockBeforeWindow(run.parts, .demo), exitNoX);
      expect('${run.err}', startsWith('demo lock: no X server'));
      expect(run.waited, everyElement(Duration.zero));
    });

    test('of the evening waits for X with its limit', () async {
      expect(await lockBeforeWindow(run.parts, .evening), exitWantsWindow);
      run.x = false;
      expect(await lockBeforeWindow(run.parts, .evening), exitNoX);
      expect(run.waited, [xWaitTimeout, xWaitTimeout]);
    });

    test('of a paid evening opens nothing', () async {
      final paid = golden('error_evening').first as Map<String, dynamic>;
      put(run.home.ledger, paid['ledger'] as String);
      put('${run.home.home}/key', 'secret');
      expect(await lockBeforeWindow(run.parts, .evening), exitOk);
      expect('${run.out}', contains('already paid'));
      expect(run.waited, isEmpty);
    });
  });

  group("tomorrow's preview", () {
    test('wants its window when tomorrow locks', () async {
      expect(await tomorrowBeforeWindow(run.parts), exitWantsWindow);
      // The window's program says it.
      expect('${run.out}', isEmpty);
    });

    test('says that X is missing', () async {
      run.x = false;
      expect(await tomorrowBeforeWindow(run.parts), exitNoX);
      expect('${run.err}', startsWith("tomorrow's preview: no X server"));
    });

    test('needs no window for a free day', () async {
      final day = Day(2026, 12, 25);
      put(run.home.freeDays, {
        day.key: {
          'id': day.key,
          'fields': {
            'state': ['free', '2026-08-01T10:00:00.000Z-0000-pc'],
          },
          'deleted': false,
        },
      });
      expect(await tomorrowBeforeWindow(run.parts), exitOk);
      expect('${run.out}', contains('no lock tomorrow'));
      expect(run.waited, isEmpty);
    });
  });
}
