/// The way to Claude on the phone and the small model, on a fake phone.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/coach/phone/phone_coach.dart';
import 'package:leetcode_guard/src/coach/phone/phone_engines.dart';
import 'package:leetcode_guard/src/coach/phone/phone_fallback.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/testing.dart';

const PhonePrompt _prompt = (
  system: 's',
  prompt: 'p',
  localSystem: 'ls',
  localPrompt: 'lp',
);

String _id(int n) => '${'0' * 25}$n';

void main() {
  var n = 0;
  final engines = PhoneClaudeEngines();

  test(
    'each ask has its own id and a short prompt for the small model',
    () async {
      final fake = FakePhoneClaude(
        answer: const PhoneAnswer(text: 'a', engine: 'local'),
      );
      PhoneClaude.instance = fake;
      expect(await engines.ready(), isTrue);
      expect((await engines.ask(_prompt, id: _id(++n))).by, 'local');
      await engines.ask(_prompt, id: _id(++n));
      expect(fake.asks.first.local!.prompt, 'lp');
      expect(fake.asks.first.id, isNot(fake.asks.last.id));
      expect(fake.asks.first.tools, isEmpty);
    },
  );

  test('not installed: not ready, and an ask fails in plain words', () async {
    PhoneClaude.instance = FakePhoneClaude(
      error: const PhoneClaudeException(PhoneClaudeException.notInstalled),
    );
    expect(await engines.ready(), isFalse);
    await expectLater(
      engines.ask(_prompt, id: _id(++n)),
      throwsA(
        isA<PhoneFailed>().having(
          (e) => e.message,
          'message',
          'Claude is not set up on the phone. It waits for the PC.',
        ),
      ),
    );
  });

  test('there but logged out: ready says what to do', () async {
    PhoneClaude.instance = FakePhoneClaude(
      statusValue: const PhoneStatus(claude: 'not_logged_in'),
    );
    await expectLater(
      engines.ready(),
      throwsA(
        isA<PhoneFailed>().having(
          (e) => e.message,
          'message',
          contains('log in in claude-phone'),
        ),
      ),
    );
  });

  test('no network and no model: ready says so', () async {
    PhoneClaude.instance = FakePhoneClaude(
      statusValue: const PhoneStatus(online: false),
    );
    await expectLater(
      engines.ready(),
      throwsA(
        isA<PhoneFailed>().having(
          (e) => e.message,
          'message',
          contains('no network'),
        ),
      ),
    );
  });

  test('a withdrawal reaches claude-phone', () async {
    final fake = FakePhoneClaude();
    PhoneClaude.instance = fake;
    await engines.cancel(_id(7));
    expect(fake.cancelled, [_id(7)]);
  });

  test('any other code is named', () {
    expect(
      phoneFailure(const PhoneClaudeException('odd')),
      'The phone could not answer (odd). It waits for the PC.',
    );
  });

  test('a used-up limit names the time', () {
    final words = phoneFailure(
      PhoneClaudeException('limit', '', DateTime(2026, 12, 27, 9, 5)),
    );
    expect(words, contains('until 09:05'));
  });
}
