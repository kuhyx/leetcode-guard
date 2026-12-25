import 'package:leetcode_guard/guard/coach/free_chain.dart';
import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';

Exception _error(String name) => switch (name) {
  'URLError' => const ModelDown('URLError', '<urlopen error refused>'),
  'TimeoutError' => const ModelDown('TimeoutError', 'timed out'),
  'GatewayError' => const ModelDown.gateway('free-best answered no text'),
  'ContextOverflowError' => const ContextOverflow('big'),
  _ => const FormatException('refusing'),
};

Duration _seconds(Object? value) =>
    Duration(microseconds: ((value! as num) * 1e6).round());

void main() {
  test('goes from model to model as Python does', () async {
    for (final row in golden('coach_free_chain').cast<Json>()) {
      final log = catchLog();
      final budgets = <double>[];
      final heard = <String>[];
      var now = const Duration(seconds: 100);

      Rung rung(int number, String said) =>
          (messages, {timeout = Duration.zero}) async {
            budgets.add(timeout.inMicroseconds / 1e6);
            now += _seconds(row['step']);
            if (said != 'ok') throw _error(said);
            return LocalReply(
              text: 'from $number',
              seconds: 1,
              promptTokens: 0,
            );
          };

      final plan = (row['plan']! as List).cast<String>();
      Json got;
      try {
        final reply = await askFree(
          [],
          timeout: _seconds(row['timeout']),
          rungs: [for (final (at, said) in plan.indexed) rung(at, said)],
          onFallback: heard.add,
          clock: () => now,
        );
        got = {'ok': reply.text};
      } on ModelDown catch (error) {
        got = {'error': error.kind, 'text': '$error'};
      } on ContextOverflow catch (error) {
        got = {'error': 'ContextOverflowError', 'text': '$error'};
      } on FormatException catch (error) {
        got = {'error': 'ValueError', 'text': error.message};
      }
      expect(got, row['got'], reason: '$row');
      expect(budgets, row['budgets'], reason: '$row');
      expect(heard, row['heard']);
      expect(log, row['logged']);
    }
  });

  test('without time no model is asked, and nobody has to listen', () async {
    catchLog();
    await expectLater(
      askFree([], timeout: Duration.zero),
      throwsA(isA<ModelDown>()),
    );
  });
}
