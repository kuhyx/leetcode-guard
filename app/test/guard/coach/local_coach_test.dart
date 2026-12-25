import 'dart:io';

import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/local_coach.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

// Stands in for `gate_detector`: any fenced block is code.
final GateDetector _gate = (
  starterIdentifiers: (turns) => {'nums'},
  allowedText: (turns) => '',
  offendingSnippets: (reply, identifiers, allowed) => [
    if (reply.contains('for i in nums')) 'for i in nums: seen[i] = target',
  ],
);

List<Object?> _row(Turn turn) => [
  turn.text,
  turn.seconds,
  turn.attempts,
  turn.withheld,
];

void main() {
  test('gates the replies as Python does', () async {
    for (final row in golden('coach_local_coach').cast<Json>()) {
      final left = (row['replies']! as List).cast<String>().iterator;
      final asked = <List<ChatMessage>>[];
      final coach = LocalCoach(
        statement: row['statement']! as String,
        history: [
          {'role': 'system', 'content': 's'},
        ],
        gate: _gate,
        chat: (messages) async {
          asked.add([
            for (final message in messages) {...message},
          ]);
          left.moveNext();
          return LocalReply(text: left.current, seconds: 1.5, promptTokens: 0);
        },
        leakGuard: (shown, texts) => [
          if (shown.contains('hash map')) ...['hash map', 'stack'],
        ],
      );
      final turns = [
        for (final said in (row['said']! as List).cast<String>())
          _row(await coach.respond(said)),
      ];
      expect(turns, row['turns'], reason: '$row');
      expect(asked, row['asked'], reason: '$row');
      expect(coach.history, row['history'], reason: '$row');
    }
  });

  test('starts with the rules and an earlier talk', () {
    final folder = tempHome().home;
    File('$folder/SKILL.md').writeAsStringSync('Rules\r\n');
    File('$folder/$postMortemFile').writeAsStringSync('After');
    final coach = LocalCoach.start(
      'P',
      skillFolder: folder,
      gate: _gate,
      history: [
        {'role': 'user', 'content': 'hi'},
      ],
    );
    expect(coach.history.first['content'], startsWith('Rules\n\nAfter\n'));
    expect(coach.history.first['content'], endsWith('P\n'));
    expect(coach.userTexts, ['hi']);
    expect(coach.leakGuard, isNull);
  });

  test('a detector with no identifiers finds nothing', () {
    final none = (
      starterIdentifiers: (turns) => <String>{},
      allowedText: _gate.allowedText,
      offendingSnippets: _gate.offendingSnippets,
    );
    expect(gateFindings(none, 'for i in nums', 'P', []), isEmpty);
    expect(_gate.allowedText([]), '');
  });
}
