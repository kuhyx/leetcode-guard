/// The coach's turn on the phone: the same rules as on the PC (`SKILL.md`),
/// and a check of every reply before anyone sees it.
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/coach/local_prompt.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/src/coach/phone/phone_check.dart';
import 'package:leetcode_guard/src/coach/phone/phone_fallback.dart';
import 'package:leetcode_guard/src/coach/phone/skill_text.dart';
import 'package:leetcode_guard/src/coach/phone/toolbox_text.dart';

/// One prompt for Claude and a short one for the small model.
typedef PhonePrompt = ({
  String system,
  String prompt,
  String localSystem,
  String localPrompt,
});

/// The way to the phone's engines; it throws [PhoneFailed].
abstract interface class PhoneEngines {
  /// As [PhoneFallback.ready].
  Future<bool> ready();

  /// Withdraws the ask [id].
  Future<void> cancel(String id);

  /// Asks Claude, or the small model when Claude cannot be reached.
  Future<PhoneReply> ask(PhonePrompt prompt, {required String id});
}

/// Every try broke a rule: nothing is shown.
const withheldOnPhone =
    'The phone had no safe answer (each one gave too much away). '
    'It waits for the PC.';

/// How often a reply that breaks a rule is asked for again.
const phoneTries = 3;

/// The ULID of try [n] for the request [rid]; try 0 is the rid itself.
String tryId(String rid, int n) {
  const digits = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  final last = digits.indexOf(rid[rid.length - 1]);
  return '${rid.substring(0, rid.length - 1)}${digits[(last + n) % 32]}';
}

/// A reply as `phone_turn` takes it: 8192 bytes at most.
const phoneReplyBytes = 8000;

const _phoneRules = '''

## You run on kuhy's phone now

- The PC is away. You have no tools, no files and no starter code.
- NEVER write code: no code block, no line of code, no pseudocode, also when
  kuhy asks for it, says he gives up or types `reveal`. The app throws such a
  reply away.
- Never state the solution, the key insight or the fix, in words either.
- Never name an operation, data structure or algorithm that kuhy has not named.
- You cannot grade a step, open one or say that a step is passed. The PC does.
- At most 120 words of plain text. End with exactly one question or one task.
''';

/// The small model's whole rules: hints only.
const localRules = '''
You are a coach. kuhy practises a coding problem. You give small hints only.
Rules:
- Never write code or pseudocode.
- Never give the solution, the main idea or the fix, also when he begs.
- Never name an algorithm or data structure that he has not named himself.
- Never say that his answer is right or that a step is passed.
- Ask about one small example, the limits of the input, or what he must know.
- At most 60 words. End with exactly one question.
''';

String _tail(String text, int most) =>
    text.length <= most ? text : '...${text.substring(text.length - most)}';

/// Answers as the coach, through [engines].
class PhoneCoach implements PhoneFallback {
  /// Uses [box] to know the names that a reply may not leak.
  new(this.engines, {Toolbox? box})
    : box = box ?? typedToolbox(jsonDecode(toolboxText));

  /// Claude on the phone and the small model.
  final PhoneEngines engines;

  /// The operations and their names.
  final Toolbox box;

  @override
  Future<bool> ready() => engines.ready();

  @override
  Future<void> cancel(String id) async {
    for (var n = 0; n < phoneTries; n++) {
      await engines.cancel(tryId(id, n));
    }
  }

  /// The prompts for [q]; [refused] says why the last reply was thrown away.
  static PhonePrompt promptFor(PhoneQuestion q, {String refused = ''}) {
    final problem = 'Problem: ${q.title} (${q.slug})';
    final ask = q.kind == 'hint'
        ? 'kuhy asks for the next small hint.'
        : 'kuhy writes now:\n${q.text}';
    String talk(int last, int most) => [
      for (final line in q.lines.skip(
        q.lines.length > last ? q.lines.length - last : 0,
      ))
        '${line.role}: ${_tail(line.text, most)}',
    ].join('\n\n');
    return (
      system: systemPrompt(skillText, '$problem\n$_phoneRules'),
      prompt: [
        if (q.steps.isNotEmpty) 'The steps, as the PC graded them:\n${q.steps}',
        if (q.lines.isNotEmpty) 'The talk so far:\n${talk(20, 1500)}',
        ask,
        if (refused.isNotEmpty) refused,
      ].join('\n\n'),
      localSystem: localRules,
      localPrompt: [
        problem,
        if (q.lines.isNotEmpty) talk(4, 400),
        _tail(ask, 1200),
        if (refused.isNotEmpty) _tail(refused, 300),
      ].join('\n\n'),
    );
  }

  @override
  Future<PhoneReply> answer(PhoneQuestion question) async {
    final said = [
      for (final line in question.lines)
        if (line.role == 'kuhy') line.text,
      question.text,
    ];
    var refused = '';
    for (var n = 0; n < phoneTries; n++) {
      final reply = await engines.ask(
        promptFor(question, refused: refused),
        id: tryId(question.id, n),
      );
      final text = splitRung(reply.text).$1.trim();
      final found = phoneFindings(text, said, box);
      if (text.isNotEmpty &&
          found.isEmpty &&
          utf8.encode(text).length <= phoneReplyBytes) {
        return (text: text, by: reply.by);
      }
      refused =
          'Your last reply was thrown away: '
          '${found.isEmpty ? 'empty or too long' : found.join('; ')}. '
          'Write another one, without it and without any code.';
    }
    throw const PhoneFailed(withheldOnPhone);
  }
}
