import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/relay_stop.dart';
import 'package:test/test.dart';

import '../golden.dart';

void main() {
  test('where the files and the port are', () {
    expect(
      relayStateDir({'HOME': '/h'}),
      '/h/.local/share/leetcode-coach/relay',
    );
    expect(relayStateDir({'HOME': '/h', relayDirEnv: ''}), startsWith('/h/'));
    expect(relayStateDir({relayDirEnv: '/d'}), '/d');
    expect(relayStateDir(), isNotEmpty);
    expect(relayPort({}), 8777);
    expect(relayPort({relayPortEnv: ''}), 8777);
    expect(relayPort({relayPortEnv: ' +9_000 '}), 9000);
    expect(() => relayPort({relayPortEnv: '0x10'}), throwsFormatException);
    expect(relayRtdbUrl({}), isNull);
    expect(relayRtdbUrl({relayRtdbEnv: ''}), isNull);
    expect(relayRtdbUrl({relayRtdbEnv: 'http://x'}), 'http://x');
    expect(cardsDryRun({relayCardsDryRunEnv: '1'}), isTrue);
    expect(cardsDryRun({relayCardsDryRunEnv: 'true'}), isFalse);
    expect(nowMs(), greaterThan(1700000000000));
    final row = golden('coach_relay_config').single as Map<String, dynamic>;
    expect(row['port'], relayDefaultPort);
    expect(row['host'], relayHost);
    expect(row['app'], relayAppName);
  });

  test('a coach error keeps its fields', () {
    const error = CoachError('no', code: 'x', retry: true, extra: {'a': 1});
    expect(
      ['$error', error.code, error.retry, error.extra],
      [
        'no',
        'x',
        true,
        {'a': 1},
      ],
    );
  });

  test('signals wake their waiters', () async {
    const long = Duration(seconds: 30);
    final stop = StopSignal();
    await stop.wait(const Duration(milliseconds: 1));
    final waiting = stop.wait(long);
    stop
      ..set()
      ..set();
    await waiting;
    await stop.wait(long);
    expect(stop.isSet, isTrue);
    final wake = Wakeup()..notify();
    final two = [wake.wait(long), wake.wait(long)];
    wake.notify();
    await Future.wait(two);
    await wake.wait(const Duration(milliseconds: 1));
    wake.notify();
    expect(durationOfSeconds(1.5), const Duration(milliseconds: 1500));
  });
}
