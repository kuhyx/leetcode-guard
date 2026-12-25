import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:leetcode_guard/guard/attempt_store.dart';
import 'package:leetcode_guard/guard/coach_view.dart';
import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/display_lines.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/harvest_run.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'status2_home.dart';

final _coach = Coach(
  loadClusters: () => {},
  clusterProgress: (_) => {},
  dueRetests: (_) => [],
  retestCommand: (slug) => slug,
  howTo: (_) => {},
);

void main() {
  test("each job fails alone, and the output is Python's", () async {
    for (final row in golden('status2_lines').cast<Json>()) {
      final log = catchLog();
      final broken = row['broken']! as List<dynamic>;
      String say(String name) =>
          broken.contains(name) ? throw StateError('boom') : '$name done';
      final out = StringBuffer();
      final code = await harvestMain(
        harvest: () async => 'idle',
        lines: fencedLines(
          push: () async => (pushed: true, reason: say('snapshot'), size: 0),
          phoneErrors: () async => say('phone errors'),
          attempts: () async => say('attempts'),
          delayed: () async => say('delayed'),
          history: () async => say('history'),
        ),
        out: out.writeln,
      );
      expect(out.toString(), row['out']);
      expect(code, row['code']);
      // The push's line also logs the stack, as Python does.
      expect([for (final line in log) line.split('\n').first], row['log']);
    }
  });

  test('a harvest that throws prints nothing and exits 1', () async {
    final log = catchLog();
    final out = <String>[];
    final code = await harvestMain(
      harvest: () async => throw StateError('boom'),
      lines: const [],
      out: out.add,
    );
    expect(code, 1);
    expect(out, isEmpty);
    expect(log.single, startsWith('harvest failed: Bad state: boom'));
  });

  test('the real jobs over an empty home, offline', () async {
    catchLog();
    final home = tempHome();
    // A tab being watched makes the attempts job fetch the submissions.
    await AttemptStore.of(home).addBeat('two-sum', 'tab', now: goldenNow);
    final lines = displayLines(
      home,
      paths: pathsOf(home),
      key: null,
      coach: _coach,
      network: MockClient((_) async => http.Response('', 500)),
      clock: () => goldenNow,
      open: (_) => (
        post: (query, variables) async => const Answer(transportError: 'no'),
        signIn: const SignIn('signed out'),
        username: 'nobody',
      ),
      systemctl: (arguments) async => null,
      notify: (title, body) async => false,
    );
    final said = [for (final line in lines) await line.write()];
    expect(said[0], startsWith('snapshot push failed: '));
    expect(said[1], 'unavailable (FirebaseAuthError)');
    expect(said.sublist(2), [
      'could not check',
      '0 offered, 0 solved, 0 held',
      'idle',
    ]);
  });
}
