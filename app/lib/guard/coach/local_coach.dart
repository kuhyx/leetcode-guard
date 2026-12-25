/// The offline /leetcode coach: the rules of `SKILL.md`, the no-solution gate
/// and the one-task check (`leetcode_coach/local_coach.py`).
///
/// Claude Code enforces the gate as a Stop hook. There is no harness here, so
/// the same detector runs on every local reply before it is shown: a blocked
/// reply goes back with the gate's reason, and after [maxTries] drafts with
/// code a fixed safe message is shown. The hook fails open instead, but a
/// small local model is likelier to keep leaking.
library;

import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/local_prompt.dart';
import 'package:leetcode_guard/guard/coach/toolbox_cards.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// The part of the rules that was split out of `SKILL.md`; the local prompt
/// includes it.
const postMortemFile = 'CLAUDE-post-mortem.md';

/// The most drafts for one message.
const maxTries = 3;

/// The model behind the coach.
typedef CoachChat = Future<LocalReply> Function(List<ChatMessage> messages);

/// What the coach needs of `gate_detector`.
typedef GateDetector = ({
  Set<String> Function(List<Json> turns) starterIdentifiers,
  String Function(List<Json> turns) allowedText,
  List<String> Function(String reply, Set<String> identifiers, String allowed)
  offendingSnippets,
});

/// The toolbox entries that a draft names too early (`PhaseGate.leaks`).
typedef LeakGuard = List<String> Function(String reply, List<String> userTexts);

/// What in [reply] the hook would block, judged on made-up transcript turns.
List<String> gateFindings(
  GateDetector gate,
  String reply,
  String statement,
  List<String> userTexts,
) {
  if (userTexts.any((text) => pythonStrip(text) == 'reveal')) return [];
  final turns = <Json>[
    for (final text in [statement, ...userTexts])
      {
        'type': 'user',
        'message': {'content': text},
      },
  ];
  final identifiers = gate.starterIdentifiers(turns);
  if (identifiers.isEmpty) return [];
  return gate.offendingSnippets(reply, identifiers, gate.allowedText(turns));
}

/// What one message of the user gave.
class Turn {
  /// A turn that shows [text].
  const new(
    this.text, {
    required this.seconds,
    required this.attempts,
    this.withheld = false,
  });

  /// The reply to show.
  final String text;

  /// How long the model took over all drafts.
  final double seconds;

  /// How many drafts there were.
  final int attempts;

  /// Whether [text] is the safe message in place of the model's.
  final bool withheld;
}

/// A local coaching conversation with the gate on every reply.
class LocalCoach {
  /// A coach that goes on from [history].
  new({
    required this.statement,
    required this.history,
    required this.gate,
    this.chat = askOllama,
    this.leakGuard,
  });

  /// A coach with the rules in [skillFolder], and after them an earlier
  /// [history] (of Claude).
  factory start(
    String statement, {
    required String skillFolder,
    required GateDetector gate,
    List<ChatMessage> history = const [],
    CoachChat chat = askOllama,
    LeakGuard? leakGuard,
  }) {
    // Python reads every kind of line end as a newline.
    String read(String name) =>
        readText('$skillFolder/$name').replaceAll(RegExp('\r\n?'), '\n');
    final prompt = systemPrompt(
      read('SKILL.md'),
      statement,
      read(postMortemFile),
    );
    return LocalCoach(
      statement: statement,
      history: [
        {'role': 'system', 'content': prompt},
        ...history,
      ],
      gate: gate,
      chat: chat,
      leakGuard: leakGuard,
    );
  }

  /// The problem, as fetched.
  final String statement;

  /// The system prompt and every message so far.
  final List<ChatMessage> history;

  /// Finds code that the reply must not hold.
  final GateDetector gate;

  /// Asks the model.
  final CoachChat chat;

  /// Off when null.
  final LeakGuard? leakGuard;

  /// Everything that the user typed so far.
  List<String> get userTexts => [
    for (final message in history)
      if (message['role'] == 'user') message['content']!,
  ];

  // A copy with the reminder on the last message; the history stays.
  List<ChatMessage> _reminded() {
    final last = history.last;
    return [
      ...history.take(history.length - 1),
      {...last, 'content': '${last['content']}$coachReminder'},
    ];
  }

  /// Adds the user's [text] and gives the first reply that passes the gate.
  Future<Turn> respond(String text) async {
    history.add({'role': 'user', 'content': text});
    final scratch = <ChatMessage>[];
    var total = 0.0;
    String? lastClean;
    for (var attempt = 1; attempt <= maxTries; attempt++) {
      final reply = await chat([..._reminded(), ...scratch]);
      total += reply.seconds;
      final (shown, cards) = splitCards(reply.text);
      final bad = gateFindings(gate, shown, statement, userTexts);
      final named = bad.isEmpty
          ? leakGuard?.call(shown, userTexts) ?? const <String>[]
          : const <String>[];
      final String reason;
      if (bad.isNotEmpty) {
        reason = gateReasonCode(bad.map((one) => '`$one`').join('; '));
      } else if (named.isNotEmpty) {
        reason = gateReasonLeak(named.join(', '));
      } else {
        lastClean = reply.text;
        if (cards != null || endsWithOneTask(splitRung(shown).$1)) {
          return _accept(reply.text, total, attempt);
        }
        reason = gateReasonShape;
      }
      scratch.addAll([
        {'role': 'assistant', 'content': reply.text},
        {'role': 'user', 'content': reason},
      ]);
    }
    // The shape is a soft rule; code is the hard one.
    if (lastClean != null) return _accept(lastClean, total, maxTries);
    history.add({'role': 'assistant', 'content': withheldReply});
    return Turn(
      withheldReply,
      seconds: total,
      attempts: maxTries,
      withheld: true,
    );
  }

  Turn _accept(String text, double seconds, int attempts) {
    history.add({'role': 'assistant', 'content': text});
    return Turn(text, seconds: seconds, attempts: attempts);
  }
}
