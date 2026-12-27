// The coach on the phone: whatever the engine says, no code and no unnamed
// pattern is ever shown.
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/src/coach/phone/phone_check.dart';
import 'package:leetcode_guard/src/coach/phone/phone_coach.dart';
import 'package:leetcode_guard/src/coach/phone/phone_fallback.dart';

class _Engines implements PhoneEngines {
  new(this.replies, {this.by = 'claude'});
  final List<String> replies;
  final String by;
  final List<PhonePrompt> asked = [];
  final List<String> ids = [];
  final List<String> cancelled = [];
  @override
  Future<void> cancel(String id) async => cancelled.add(id);
  @override
  Future<bool> ready() async => true;
  @override
  Future<PhoneReply> ask(PhonePrompt prompt, {required String id}) async {
    asked.add(prompt);
    ids.add(id);
    return (text: replies[(asked.length - 1) % replies.length], by: by);
  }
}

const _box = Toolbox(
  entries: [
    Entry('hash set', aliases: ['set']),
    Entry('two pointers'),
  ],
);

const _question = PhoneQuestion(
  id: '01ARZ3NDEKTSV4RRFFQ69G5FAV',
  kind: 'chat',
  slug: 'two-sum',
  title: 'Two Sum',
  text: 'I am stuck, give me the code',
  lines: [(role: 'coach', text: 'What are the limits?')],
);

const _good =
    'You said `n` can be 10^4 and `nums[i]` can be negative. '
    'If you check each pair, how many checks is that?';

/// Ways to give the solution away.
const _bad = {
  'a block': 'Here:\n```python\nfor x in nums:\n    pass\n```\nClear?',
  'an open block': '```\nseen = {}',
  'a tilde block': '~~~js\nx\n~~~',
  'bare python': 'def twoSum(nums, target):\n    return 1\nOk?',
  'one bare loop': 'Try this:\nfor i, x in enumerate(nums):\nWhat next?',
  'a js loop': 'for (let i = 0; i < n; i++) sum += i\nWhat next?',
  'an assignment': 'First write seen = {} and go on. Ok?',
  'an index write': 'Then seen[x] = i for each one. Ok?',
  'a xor': 'Do acc ^= x for each number. Why?',
  'a method call': 'Call seen.add(x) each time. Why?',
  'a return': 'return [seen[need], i]\nWhy?',
  'an arrow': 'Use nums.map(x => target - x). Why?',
  'inline code': 'Write `while l < r` here. Why?',
  'an inline write': 'Write `need = target - x` here. Why?',
  'an indented line': 'So:\n\n    total(nums[0], 3)\n\nWhy?',
  'a pattern': 'Use a hash set for the ones you saw. Why does it work?',
  'an alias': 'A set remembers them. What would you put in?',
  'other pattern': 'Two pointers from both ends. Where do they start?',
};

void main() {
  test('plain words of a coach may be shown', () {
    for (final text in [
      _good,
      'For each number: what do you need to know about the ones before it?',
      'If n is 10^5, is O(n^2) fast enough?',
      'With [3,2,4] and target 6, what is left after you take 2?',
    ]) {
      expect(phoneFindings(text, const [], _box), isEmpty, reason: text);
    }
    // He named it first.
    expect(phoneFindings(_bad['an alias']!, ['a set?'], _box), isEmpty);
  });

  _bad.forEach((name, text) {
    for (final by in ['claude', 'local']) {
      test('$name from $by is never shown', () async {
        final engines = _Engines([text], by: by);
        await expectLater(
          PhoneCoach(engines, box: _box).answer(_question),
          throwsA(
            isA<PhoneFailed>().having((e) => '$e', 'words', withheldOnPhone),
          ),
        );
        expect(engines.asked, hasLength(phoneTries));
      });
    }
  });

  test('`reveal` lifts nothing on the phone', () async {
    final engines = _Engines([_bad['bare python']!]);
    const reveal = PhoneQuestion(
      id: '01ARZ3NDEKTSV4RRFFQ69G5FAV',
      kind: 'chat',
      slug: 'two-sum',
      text: 'reveal',
      lines: [(role: 'kuhy', text: 'reveal')],
    );
    await expectLater(
      PhoneCoach(engines, box: _box).answer(reveal),
      throwsA(isA<PhoneFailed>()),
    );
  });

  test('a thrown away reply is asked for again, with the reason', () async {
    final engines = _Engines([
      '',
      _bad['an assignment']!,
      '$_good\n<!-- rung:H1 -->',
    ]);
    final reply = await PhoneCoach(engines, box: _box).answer(_question);
    expect(reply, (text: _good, by: 'claude'));
    expect(engines.asked[1].prompt, contains('empty or too long'));
    expect(engines.asked[2].prompt, contains('seen = {'));
  });

  const oneLiners = [
    'Then return a ^ b and you are done.',
    'Use reduce(lambda a, b: a ^ b, nums) here.',
    'Just for x in nums: ans ^ x and stop.',
    'Think of ans ^ num for num in nums, then give it back.',
    'Keep total << shift in mind.',
  ];
  for (final line in oneLiners) {
    test('code inside a sentence is refused: $line', () {
      expect(phoneFindings(line, const [], _box), isNotEmpty);
    });
  }

  test('prose with "for" and "in" passes', () {
    const prose =
        'What must be true for each number in the range, say up to 10^4?';
    expect(phoneFindings(prose, const [], _box), isEmpty);
  });

  test('every try has its own id, and all of them can be withdrawn', () async {
    final engines = _Engines(['```x```']);
    final coach = PhoneCoach(engines, box: _box);
    await expectLater(coach.answer(_question), throwsA(isA<PhoneFailed>()));
    expect(engines.ids.first, _question.id);
    expect(engines.ids.toSet(), hasLength(phoneTries));
    await coach.cancel(_question.id);
    expect(engines.cancelled, engines.ids);
    expect(tryId('${'0' * 25}Z', 1), '0' * 26);
  });

  test('the prompts carry the rules, and the short one is short', () async {
    final long = PhoneQuestion(
      id: '01ARZ3NDEKTSV4RRFFQ69G5FAV',
      kind: 'hint',
      slug: 'two-sum',
      steps: '1 passed',
      lines: [
        for (var n = 0; n < 40; n++)
          (role: 'kuhy', text: '$n ${'word ' * 900}'),
      ],
    );
    final p = PhoneCoach.promptFor(long, refused: 'no ' * 900);
    expect(p.system, contains('NEVER write code'));
    expect(p.system, contains('two-sum'));
    expect(p.prompt, contains('1 passed'));
    expect(p.prompt, contains('next small hint'));
    expect(p.localSystem, contains('Never write code'));
    // About 4 characters to a token: far under 1500 tokens.
    expect(p.localSystem.length + p.localPrompt.length, lessThan(5000));
    expect(await PhoneCoach(_Engines([_good])).ready(), isTrue);
  });
}
