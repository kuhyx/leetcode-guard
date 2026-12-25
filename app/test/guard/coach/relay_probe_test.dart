import 'package:leetcode_guard/guard/coach/relay_probe.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/submission.dart';
import 'package:test/test.dart';

import '../golden.dart';

void main() {
  test('three answers, a minute apart', () async {
    final log = catchLog();
    var time = 5.0;
    SolveProbe? answer = const SolveProbe.known([], '');
    final probe = AcceptedProbe(
      () async => answer ?? (throw StateError('boom')),
      monotonic: () => time,
    );
    expect(probe.due(), isTrue);
    expect(await probe.check('a', 1000), probeNotYet);
    expect(probe.due(), isFalse);
    time += probeEveryS;
    expect(probe.due(), isTrue);
    answer = const SolveProbe.known([
      AcSubmission(
        id: '1',
        title: 'A',
        slug: 'a',
        timestamp: 2,
        lang: 'javascript',
      ),
    ], '');
    expect(await probe.check('a', 2000), probeAccepted);
    expect(await probe.check('a', 2001), probeNotYet);
    expect(await probe.check('b', 0), probeNotYet);
    answer = const SolveProbe.unknown('down');
    expect(await probe.check('a', 0), probeUnknown);
    answer = null;
    expect(await probe.check('a', 0), probeUnknown);
    expect(log.first, 'Accepted probe unusable: down');
    expect(log.last, startsWith('the Accepted probe failed: Bad state: boom'));
  });

  test('the own clock', () async {
    final probe = AcceptedProbe(() async => const SolveProbe.known([], ''));
    await probe.check('a', 0);
    expect(probe.due(), isFalse);
  });
}
