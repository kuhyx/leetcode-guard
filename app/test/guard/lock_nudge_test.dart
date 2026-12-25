import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_nudge.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'lock_after.dart';
import 'lock_fakes.dart';
import 'wire.dart';

void main() {
  RunState run() => RunState(demo: false, started: Duration.zero);

  test('bursts as in Python', () async {
    catchLog();
    for (final row in golden('session_nudge').cast<Map<String, dynamic>>()) {
      final later = Later();
      final seen = <List<Object>>[];
      late final Nudges nudges;
      nudges = Nudges(
        fakeDeps(later: later),
        run(),
        check: () => seen.add([later.now.inMilliseconds, 'check']),
        onChange: () => seen.add([later.now.inMilliseconds, nudges.verifying]),
      );
      await nudges.start();
      final credit = row['credit'] as int?;
      final steps = [...(row['rings'] as List<dynamic>).cast<int>(), ?credit]
        ..sort();
      for (final at in steps) {
        await later.pass(Duration(milliseconds: at) - later.now);
        at == credit ? nudges.endBurst() : nudges.ring();
      }
      await later.pass(const Duration(seconds: 20));
      expect(seen, row['seen'], reason: '$row');
    }
  });

  test('a real bell rings until the lock closes', () async {
    catchLog();
    var checks = 0;
    final later = Later();
    final state = run();
    final nudges = Nudges(
      fakeDeps(nudgePort: 0, later: later),
      state,
      check: () => checks++,
      onChange: () {},
    );
    addTearDown(nudges.stop);
    expect(nudges.port, isNull);
    await nudges.start();
    expect(nudges.down, isFalse);
    await ask(nudges.port!, 'POST /nudge HTTP/1.1\r\n\r\n');
    expect(checks, 1);
    expect(nudges.verifying, isTrue);

    // Its port is taken for the next one.
    final second = Nudges(
      fakeDeps(nudgePort: nudges.port),
      state,
      check: () {},
      onChange: () {},
    );
    await second.start();
    expect(second.down, isTrue);
    await second.stop();

    await nudges.stop();
    await nudges.stop();
    expect(nudges.port, isNull);
    expect(nudges.verifying, isFalse);
    await later.pass(const Duration(seconds: 20));
    state.closed = true;
    nudges.ring();
    expect(checks, 1);
  });

  test('stopped while it opens, the port is closed again', () async {
    final nudges = Nudges(
      fakeDeps(nudgePort: 0),
      run(),
      check: () {},
      onChange: () {},
    );
    final opening = nudges.start();
    await nudges.stop();
    await opening;
    expect(nudges.port, isNull);
  });
}
