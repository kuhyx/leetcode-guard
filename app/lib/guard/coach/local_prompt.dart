/// What the offline coach tells the model, and the check that a reply ends
/// on one task (`leetcode_coach/local_prompt.py`).
library;

import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// What is shown when the model gave code away twice.
const withheldReply =
    "(My draft gave away code, so I held it back.) Let's go one step "
    'smaller: in your own words, what does your current approach do with '
    'each number as it reads it?';

/// Goes after the newest message, for the model only: the history and the
/// gate never see it. The model follows a line next to the question far better
/// than the rules at the top of a prompt of 3000 tokens.
const coachReminder =
    '\n\n[coach reminder, not from kuhy: one hint rung at most; never state '
    'the key insight, the data structure or the fix; never answer your own '
    "question; no code with the starter's names; end with exactly one "
    'question or one instruction.]';

/// Stands between the coach's rules and the problem.
const localNotes = r'''

## Local client notes (you are running offline, not in Claude Code)

- You have NO tools. The problem statement and starter code are already below;
  never say you will fetch, run or test anything.
- Write plain markdown for a terminal. No emoji.
- Never write code that uses the starter's function or parameter names unless
  kuhy has typed `reveal`. A client-side gate rejects such replies.
- Never name an operation, data structure or algorithm before kuhy has
  written code (unless kuhy named it first) -- not even inside a calibration
  question. Ask about the properties kuhy listed instead.
- The LAST line of every reply is exactly one question or one instruction for
  kuhy; only the `<!-- rung:Hn -->` line may follow it. ONE question mark in
  the closing paragraph: never stack questions ("What happens? Why?").
- Never state the key insight, the fix, or what the code "must" do. On a buggy
  paste, describe what the data does on one concrete input from the examples
  ("with [3,2,4] and target 6, at i=0 `seen` already holds 3 when the lookup
  runs") and ask what that lookup returns. kuhy names the fix, not you.
- When kuhy gives up or begs for the answer, do not just point at `reveal`:
  drop back one rung and end with a smaller question. You may mention once
  that typing `reveal` ends the exercise.
- Never repeat a previous reply. Answer what kuhy just wrote.
- For the post-mortem cards (§5b), do NOT print a Bash command. Emit one
  fenced block tagged `cards` naming the toolbox entries, e.g.
  ```cards
  {"toolbox": ["<entry name>", "<entry name>"]}
  ```
  The client builds the property cards and shows the result. Never append to
  the toolbox from this client: tell kuhy to do it in a Claude session.

# The problem (already fetched)

''';

/// Tells the model that its reply holds the code [snippets].
String gateReasonCode(String snippets) =>
    'leetcode gate: your reply hands kuhy code they can paste -- $snippets. '
    'Rewrite it without that snippet: describe the data or name the '
    'construct, and keep the one question at the end.';

/// Tells the model that its reply names the operations or structures [names].
String gateReasonLeak(String names) =>
    'leetcode gate: your reply names $names before kuhy has written any '
    'code. Rewrite it without naming an operation or structure: ask about '
    'the properties the operation needs, and keep the one question at the '
    'end.';

/// Tells the model that its reply does not end on one task.
const gateReasonShape =
    'leetcode gate: end with exactly ONE question or ONE instruction -- '
    'your closing paragraph asks more than one thing or ends on neither. '
    'Rewrite it.';

final _rung = RegExp(
  '<!--$pythonSpace*rung:$pythonSpace*(H[0-3])$pythonSpace*-->',
);
final _imperative = RegExp(
  '^(?:try|write|predict|explain|tell|describe|trace|run|paste|list|sketch|'
  'walk|show|give|say|name|work|think|check|change|fix|look|answer|type|'
  'fill|pick|do)(?!$pythonWord)',
  caseSensitive: false,
  unicode: true,
);
final _fetchStep = RegExp(
  r'## 1\. Fetch the problem.*?(?=\n## 2\.)',
  dotAll: true,
);
final _codeBlock = RegExp('```.*?```', dotAll: true);
final _paragraphEnd = RegExp('\n$pythonSpace*\n');
final _quoted = RegExp('"[^"]*"|“[^”]*”');
final _marks = RegExp('[*_>`()]');
final _sentenceEnd = RegExp('(?<=[.?!])$pythonSpace+');

const _frontMatterEnd = '\n---\n';

/// The rules in [skill] (`SKILL.md`) without its front matter, the fetch step
/// and the part on Claude's models, then the problem in [statement].
///
/// [appendix] is the post-mortem text that the rules point at: the offline
/// model cannot open a file.
String systemPrompt(String skill, String statement, [String appendix = '']) {
  var body = skill;
  if (skill.startsWith('---')) {
    final end = skill.indexOf(_frontMatterEnd);
    if (end < 0) throw const FormatException('SKILL.md: open front matter');
    body = skill.substring(end + _frontMatterEnd.length);
  }
  body = body.replaceAll(_fetchStep, '').split('\n## Model and client').first;
  final more = pythonStrip(appendix);
  return [
    '${pythonStrip(body)}\n',
    if (more.isNotEmpty) '\n$more\n',
    localNotes,
    '${pythonStrip(statement)}\n',
  ].join();
}

/// Whether the last paragraph of [text] asks at most one question and its
/// last sentence is a task: a question or an instruction.
///
/// "Is it sorted? Predict before you look." is one task, two question marks
/// are two. Code is no prose, and a quoted question is not a second one.
bool endsWithOneTask(String text) {
  final paragraphs = text
      .replaceAll(_codeBlock, '\n\n')
      .split(_paragraphEnd)
      .map(pythonStrip)
      .where((one) => one.isNotEmpty);
  if (paragraphs.isEmpty) return false;
  final last = pythonStrip(
    paragraphs.last.replaceAll(_quoted, 'it').replaceAll(_marks, ''),
  );
  if ('?'.allMatches(last).length > 1) return false;
  final sentence = last.split(_sentenceEnd).last;
  return sentence.endsWith('?') || _imperative.hasMatch(foldedI(sentence));
}

/// [text] without its `<!-- rung:H1 -->` markers, and the last hint rung that
/// they name: it is logged and never shown.
(String, String?) splitRung(String text) {
  final rungs = _rung.allMatches(text);
  if (rungs.isEmpty) return (text, null);
  return (pythonStrip(text.replaceAll(_rung, '')), rungs.last[1]);
}
