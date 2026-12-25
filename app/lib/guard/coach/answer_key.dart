/// The grader's answer key (`leetcode_coach/answer_key.py`), from
/// `answer_key.json`. It is never shown to kuhy.
library;

import 'package:leetcode_guard/guard/coach/toolbox.dart';

/// What a correct run of one problem looks like.
class Answer {
  /// One problem's key.
  const new({
    required this.designRule,
    required this.entries,
    required this.alsoAccepted,
    required this.keyRequirements,
    required this.postmortemPoints,
  });

  /// What the binding constraint forces, in one sentence.
  final String designRule;

  /// The toolbox entries that solve it.
  final List<String> entries;

  /// Correct entries that are not the intended one.
  final List<String> alsoAccepted;

  /// The properties the requirement list must contain.
  final List<String> keyRequirements;

  /// What a good post-mortem names.
  final List<String> postmortemPoints;
}

/// The parsed answer key at [path]. Throws `FileSystemException` or
/// [FormatException].
Map<String, Object?> loadAnswerKey(String path) => switch (readJsonFile(path)) {
  final Map<String, Object?> data => data,
  _ => throw const FormatException('the answer key is no object'),
};

Answer _answer(Object? raw) {
  if (raw case {'design_rule': final String rule}) {
    return Answer(
      designRule: rule,
      entries: strings(raw['entries'], 'entries'),
      alsoAccepted: strings(
        raw.containsKey('also_accepted')
            ? raw['also_accepted']
            : const <Object?>[],
        'also_accepted',
      ),
      keyRequirements: strings(raw['key_requirements'], 'key_requirements'),
      postmortemPoints: strings(raw['postmortem_points'], 'postmortem_points'),
    );
  }
  throw const FormatException(
    'every answer needs an object with a string design_rule',
  );
}

/// The typed key at [path], by slug. Throws `FileSystemException`, or
/// [FormatException] for a malformed file.
Map<String, Answer> loadAnswers(String path) {
  final problems = loadAnswerKey(path)['problems'];
  if (problems is! Map<String, Object?>) {
    throw const FormatException('problems must map each slug to its answer');
  }
  return {
    for (final MapEntry(:key, :value) in problems.entries) key: _answer(value),
  };
}
