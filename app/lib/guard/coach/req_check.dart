/// Judges kuhy's requirement list, and ambiguous code, on a cheap model: haiku,
/// then the free chain, and when neither answers the gate fails open
/// (`unverified`).
///
/// The checker may only name missing properties of the toolbox vocabulary.
/// That is enforced here: any other word is dropped, since an entry name is a
/// leak and an invented property is noise.
library;

import 'package:leetcode_guard/guard/coach/req_prompts.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

export 'package:leetcode_guard/guard/coach/req_prompts.dart';

/// A checker answer: verdict, the missing properties, and who answered.
class Check {
  /// An answer.
  const new(this.verdict, {this.missing = const [], this.via = 'none'});

  /// `pass`, `incomplete` or `unverified`.
  final String verdict;

  /// The properties the list does not state.
  final List<String> missing;

  /// Who answered.
  final String via;
}

/// `claude_cli.ask`. A missing binary or a timeout is an error reply, never an
/// exception.
typedef ClaudeAsk = Future<Map<String, Object?>> Function(
  List<String> args,
  String prompt, {
  required Duration timeout,
});

/// `claude_cli.is_limit_hit`.
typedef LimitHit = bool Function(Map<String, Object?> reply);

/// A structured model function; anything it throws counts as no answer.
typedef ModelAsk = Future<Object?> Function(
  String system,
  String prompt,
  Map<String, Object?> schema,
);

/// What the free chain answered, and which rung did.
typedef FreeReply = ({String text, String via});

/// `free_chain.chat`. Throws an [Exception] when no rung answers: transport,
/// timeout or context overflow.
typedef FreeChat = Future<FreeReply> Function(
  List<Map<String, String>> messages, {
  required Duration timeout,
});

/// Who can be asked. With [model] it is asked instead of haiku.
class Models {
  /// The models of one process.
  const new({
    required this.claude,
    required this.limitHit,
    required this.free,
    this.model,
  });

  /// Haiku's `claude -p`.
  final ClaudeAsk claude;

  /// Whether a reply says the plan is spent.
  final LimitHit limitHit;

  /// The fallback.
  final FreeChat free;

  /// A structured model function in haiku's place.
  final ModelAsk? model;

  /// The same models with [ask] in haiku's place.
  Models asking(ModelAsk ask) =>
      Models(claude: claude, limitHit: limitHit, free: free, model: ask);
}

// Where the object that opens at [start] closes, or null.
int? _closes(String text, int start) {
  var depth = 0;
  var quoted = false;
  for (var i = start; i < text.length; i++) {
    final char = text[i];
    if (quoted) {
      if (char == r'\') i++;
      if (char == '"') quoted = false;
    } else if (char == '"') {
      quoted = true;
    } else if (char == '{') {
      depth++;
    } else if (char == '}' && --depth == 0) {
      return i + 1;
    }
  }
  return null;
}

/// The JSON object starting at the first `{`; fences and chatter are ignored.
Map<String, Object?>? extractJson(String text) {
  final start = text.indexOf('{');
  if (start < 0) return null;
  try {
    final end = _closes(text, start);
    final found = decodeLine(text.substring(start, end));
    return found is Map<String, Object?> ? found : null;
  } on FormatException catch (error) {
    guardLog('checker answer is not a JSON object: $error');
    return null;
  }
}

/// A validated verdict, or null when the answer is unusable.
Check? parseVerdict(Object? answer, Map<String, String> vocabulary) {
  if (answer is! Map<String, Object?>) return null;
  final verdict = answer['verdict'];
  if (verdict != 'pass' && verdict != 'incomplete') return null;
  final missing = answer.containsKey('missing')
      ? answer['missing']
      : const <Object?>[];
  if (missing is! List<Object?>) return null;
  if (verdict == 'pass') return const Check('pass');
  final kept = [
    for (final m in missing)
      if (m is String && vocabulary.containsKey(m)) m,
  ];
  return kept.isEmpty ? null : Check('incomplete', missing: kept);
}

/// The checker's user message: problem, list, vocabulary, toolbox.
String checkPrompt(String statement, String req, Toolbox box) {
  final vocabulary = [
    for (final MapEntry(:key, :value) in box.properties.entries)
      '- $key: $value',
  ].join('\n');
  final sets = [
    for (final e in box.entries)
      if (e.properties.isNotEmpty) '- ${e.properties.join(', ')}',
  ].join('\n');
  return '## Problem\n${pyStrip(statement)}\n\n'
      '## Requirement list\n${pyStrip(req)}\n\n'
      '## Property vocabulary\n$vocabulary\n\n'
      '## Property sets the known operations offer\n$sets\n';
}

Future<T?> _first<T extends Object>(
  Models models,
  String system,
  String prompt,
  T? Function(Object?) validate,
  Map<String, Object?> schema,
) async {
  if (models.model case final ask?) {
    try {
      return validate(await ask(system, prompt, schema));
    } on Object catch (error) {
      guardLog('model function could not answer: $error');
      return null;
    }
  }
  final reply = await models.claude(
    [...haikuArgs, '--system-prompt', system],
    prompt,
    timeout: haikuTimeout,
  );
  if (models.limitHit(reply)) return null;
  return switch (reply['result']) {
    final String result => validate(extractJson(result)),
    _ => validate(null),
  };
}

/// The first validated answer and who gave it, then the free chain.
Future<(T, String)?> askModels<T extends Object>(
  Models models,
  String system,
  String prompt,
  T? Function(Object?) validate, {
  Map<String, Object?> schema = const {'type': 'object'},
}) async {
  final got = await _first(models, system, prompt, validate, schema);
  if (got != null) return (got, models.model == null ? 'haiku' : 'model');
  final FreeReply local;
  try {
    local = await models.free([
      {'role': 'system', 'content': system},
      {'role': 'user', 'content': prompt},
    ], timeout: localTimeout);
  } on Exception catch (error) {
    guardLog('the free models could not answer the check either: $error');
    return null;
  }
  final value = validate(extractJson(local.text));
  return value == null ? null : (value, local.via);
}

/// Judges [req] against the problem; `unverified` when nobody can.
Future<Check> checkReq(
  Models models,
  String statement,
  String req,
  Toolbox box,
) async {
  if (box.properties.isEmpty) {
    guardLog('no property vocabulary: the req list stays unverified');
    return const Check('unverified');
  }
  final got = await askModels(
    models,
    checkSystem,
    checkPrompt(statement, req, box),
    (answer) => parseVerdict(answer, box.properties),
    schema: checkSchema,
  );
  if (got == null) return const Check('unverified');
  final (verdict, via) = got;
  return Check(verdict.verdict, missing: verdict.missing, via: via);
}

bool? _codeFlag(Object? answer) => switch (answer) {
  {'code': final bool flag} => flag,
  _ => null,
};

/// The model's call on a block the rules could not decide; prose if unsure.
Future<bool> looksLikeCode(Models models, String block) async {
  final got = await askModels(
    models,
    codeSystem,
    block,
    _codeFlag,
    schema: codeSchema,
  );
  return got?.$1 ?? false;
}
