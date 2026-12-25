/// Steps 1 and 5 on a cheap model, and the rules every feedback obeys
/// (`leetcode_coach/relay/graders.py`).
///
/// When no model answers the step passes `unverified`: a grader outage must
/// never wall the user in. Feedback may not name a toolbox entry too early and
/// may not quote the answer key.
library;

import 'package:leetcode_guard/guard/coach/answer_key.dart';
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';

/// The grades a model may give.
const grades = ['pass', 'partial', 'fail'];

/// Words in a row from the key that count as a quote.
const quoteWords = 5;

const _postmortemStep = 5;

/// The feedback of a step no grader could check.
const unverifiedFeedback =
    'Not checked: the grader could not be reached, so this step counts.';

/// Step 1's plain missing-property line.
const constraintHint = 'Name the limit that binds and say what it rules out.';

const _rules =
    'Reply with ONE JSON object and nothing else: {"grade": "pass" | '
    '"partial" | "fail", "feedback": "<one or two sentences>"}. The feedback '
    'names what is missing as a property of a good answer. Never name an '
    'operation, a data structure or an algorithm, never give the solution, and '
    'never quote or paraphrase the reference: it is secret.';

/// Step 1's system prompt.
const constraintSystem =
    "You grade one step of a student's method for a programming problem: "
    'naming the binding constraint and what it forces. pass = the answer names '
    'the limit that binds and what it rules out or forces; partial = only one '
    'of the two; fail = neither. $_rules';

/// Step 5's system prompt.
const postmortemSystem =
    "You grade a student's post-mortem, written after solving a programming "
    'problem: which properties of the operation did the work, and how they '
    'could have found it from the constraints. pass = it names the key '
    'properties and at least one of the reference points; partial = some of '
    'them; fail = none. Property names from the key list may be used in the '
    'feedback. $_rules';

/// One grader answer.
typedef Grade = ({String grade, String feedback, String via});

(String, String)? _valid(Object? obj) {
  if (obj is! Map<String, Object?>) return null;
  final grade = obj['grade'];
  if (grade is! String || !grades.contains(grade)) return null;
  final feedback = obj.containsKey('feedback') ? obj['feedback'] : '';
  return feedback is String ? (grade, pyStrip(feedback)) : null;
}

String _prompt(int step, String statement, String answer, Answer key) {
  final String reference;
  if (step == 1) {
    reference = '## Reference rule (secret)\n${key.designRule}';
  } else {
    final points = key.postmortemPoints.map((p) => '- $p').join('\n');
    reference =
        '## Reference (secret)\nRule: ${key.designRule}\n'
        'Key properties: ${key.keyRequirements.join(', ')}\nPoints:\n$points';
  }
  return '## Problem\n${pyStrip(statement)}\n\n$reference\n\n'
      "## Student's answer\n${pyStrip(answer)}\n";
}

/// Grades step 1 (constraint) or 5 (post-mortem).
Future<Grade> modelGrade(
  Models models,
  int step,
  String statement,
  String answer,
  Answer key,
) async {
  final got = await askModels(
    models,
    step == 1 ? constraintSystem : postmortemSystem,
    _prompt(step, statement, answer, key),
    _valid,
  );
  if (got == null) {
    return (grade: 'pass', feedback: unverifiedFeedback, via: 'unverified');
  }
  final ((grade, feedback), via) = got;
  return (grade: grade, feedback: feedback, via: via);
}

final _word = RegExp('[a-z0-9]+');

List<String> _words(String text) => [
  for (final match in _word.allMatches(text.toLowerCase())) match[0]!,
];

/// Whether [feedback] repeats [quoteWords] consecutive words of the key.
bool quotesKey(String feedback, Answer key) {
  final said = _words(feedback).join(' ');
  for (final source in [key.designRule, ...key.postmortemPoints]) {
    final words = _words(source);
    for (var i = 0; i + quoteWords <= words.length; i++) {
      if (said.contains(words.sublist(i, i + quoteWords).join(' '))) {
        return true;
      }
    }
  }
  return false;
}

/// The plain missing-property line a rejected feedback becomes.
String fallbackFeedback(int step, Answer key) => step == _postmortemStep
    ? 'Say which properties did the work: ${key.keyRequirements.join(', ')}'
    : constraintHint;

/// [feedback], or [fallbackFeedback] when it names an entry early or quotes
/// the key.
String safeFeedback(
  String feedback, {
  required int step,
  required Answer key,
  required Toolbox box,
  required List<String> userTexts,
  required bool codeSeen,
}) {
  final early = !codeSeen && leakedNames(feedback, userTexts, box).isNotEmpty;
  return early || quotesKey(feedback, key)
      ? fallbackFeedback(step, key)
      : feedback;
}
