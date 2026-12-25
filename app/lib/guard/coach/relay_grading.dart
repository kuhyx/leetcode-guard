/// Grades steps 1, 2, 3 and 5, or lets the user continue (force).
///
/// Every graded try is one `grade` event, which the step machine reads back.
/// The grade reaches the coach as a note on its next turn and the chat at
/// once. A step-5 pass builds the cards and ends the session; so does forcing
/// step 5, without cards.
library;

import 'package:leetcode_guard/guard/coach/answer_key.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/relay_cards.dart';
import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/relay_graders.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/relay_steps.dart';
import 'package:leetcode_guard/guard/coach/relay_toolbox_grade.dart';
import 'package:leetcode_guard/guard/coach/relay_turns.dart';
import 'package:leetcode_guard/guard/coach/shape.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';

/// The step graded against the toolbox.
const _toolboxStep = 3;

const _postmortemStep = 5;

/// The feedback of a property list that is code.
const readsAsCode =
    'This reads as code. List the properties the operation must have, in '
    'words.';

/// The feedback of a property list that names a tool.
const namesATool =
    'This names an operation or a structure. List the properties it must have '
    'instead, without naming it.';

// `phase.REQ_RE`.
final _reqPrefix = RegExp(
  '^$pySpace*req$pySpace*:',
  caseSensitive: false,
  unicode: true,
);

/// `(grade, feedback, via)`.
typedef _Verdict = (String, String, String);

String _or(Object? value, String other) => switch (value) {
  null || false || 0 || '' => other,
  _ => pythonStr(value),
};

/// Step 2 through the phase gate; a list that is code or names a tool fails.
/// A SQL problem's step 2 is the output shape.
Future<_Verdict> _requirements(
  Session session,
  String answer,
  Toolbox box,
) async {
  final text = pyStrip(answer);
  final sql = await session.gate.sql();
  final prefix = sql && shapePrefix.hasMatch(text) ? shapePrefix : _reqPrefix;
  final words = pyStrip(text.replaceFirst(prefix, ''));
  if (regexVerdict(words) ?? false) return ('fail', readsAsCode, 'toolbox');
  if (!sql && leakedNames(words, const [], box).isNotEmpty) {
    return ('fail', namesATool, 'toolbox');
  }
  await session.gate.screen(prefix.hasMatch(text) ? text : 'req: $text');
  final check = session.events().lastWhere((e) => e['event'] == 'req_check');
  final via = _or(check['via'], 'unverified');
  if (check['verdict'] == 'pass') return ('pass', '', via);
  if (check['verdict'] == 'unverified') {
    return ('pass', unverifiedFeedback, 'unverified');
  }
  final missing = [
    if (check['missing'] case final List<Object?> found)
      for (final m in found) pythonStr(m),
  ];
  final lines = [
    if (sql)
      for (final h in hints(missing)) '- $h'
    else
      for (final m in missing)
        if (box.properties.containsKey(m)) '- ${propertyLine(m, box)}',
  ];
  return ('partial', ['It does not yet say:', ...lines].join('\n'), via);
}

_Verdict _toolbox(List<String> picks, Answer key, Toolbox box) {
  final unknown = [
    for (final p in picks)
      if (resolveEntry(p, box) == null) p,
  ];
  if (unknown.isNotEmpty) {
    throw CoachError(
      'Not in the toolbox: ${unknown.join(', ')}',
      code: 'bad_request',
    );
  }
  final (grade, feedback) = gradePicks(picks, key, box);
  return (grade, feedback, 'toolbox');
}

Future<_Verdict> _graded(
  CoachHost host,
  Session session,
  int n,
  Json body,
) async {
  final key = host.deps.answers()[session.slug]!;
  final box = host.deps.box();
  if (n == _toolboxStep) {
    final picks = [
      if (body['picks'] case final List<Object?> list)
        for (final p in list) pythonStr(p),
    ];
    return _toolbox(picks, key, box);
  }
  final answer = pythonStr(body['answer']);
  if (n == reqStep) return await _requirements(session, answer, box);
  final statement = await sessionStatement(host, session);
  final got = await modelGrade(
    host.deps.models,
    n,
    _or(statement, session.slug),
    answer,
    key,
  );
  final feedback = safeFeedback(
    got.feedback,
    step: n,
    key: key,
    box: box,
    userTexts: [
      for (final line in session.chat.values)
        if (line['role'] == 'kuhy') _or(line['text'], ''),
    ],
    codeSeen: session.gate.codeSeen(),
  );
  return (got.grade, feedback, got.via);
}

/// Logs one grade event, shows it and notes it for the coach; the step now
/// open.
int? _record(Session session, Json event, int at) {
  session.logEvent('grade', event);
  final (kind, text) = gradeLine(event);
  session.add('system', kind, text, at);
  final next = openStep(deriveSteps(session.events()))?.n;
  final what = event['forced'] == true
      ? 'continued without a pass'
      : 'graded ${event['grade']}';
  final opened = next == null ? 'all steps done' : 'step $next open';
  session.notes.add(
    '[app: step ${event['step']} $what on try ${event['attempt']}; $opened]',
  );
  return next;
}

Json _force(CoachHost host, Session session, Step step) {
  if (!step.canForce) {
    throw const CoachError(
      'You can continue after $forceAfter tries without a pass.',
      code: 'cannot_force',
    );
  }
  final at = host.now();
  final next = _record(session, {
    'step': step.n,
    'grade': _or(step.last?['grade'], 'fail'),
    'attempt': step.attempts,
    'forced': true,
    'feedback': '',
    'via': _or(step.last?['via'], 'unverified'),
    'at': at,
  }, at);
  if (step.n == _postmortemStep) host.end(session, 'done');
  return {'step': step.n, 'forced': true, 'next_step': next};
}

/// Grades (or forces) `body.step` of the live session.
Future<Json> gradeStep(CoachHost host, Session session, Json body) async {
  // The protocol lets only an int from 1 to 5 through.
  final n = body['step']! as int;
  final step = deriveSteps(session.events())[n - 1];
  final force = body['force'] == true;
  if (force && n == implementStep) {
    throw const CoachError(
      'Step 4 passes only when LeetCode shows an Accepted.',
      code: 'cannot_force',
    );
  }
  if (step.status == 'locked') {
    throw CoachError(
      'Step $n opens once step ${n - 1} is passed or continued.',
      code: 'step_locked',
    );
  }
  if (step.done) {
    throw CoachError('Step $n is already done.', code: 'step_done');
  }
  if (force) return _force(host, session, step);
  final attempt = step.attempts + 1;
  final (grade, feedback, via) = await _graded(host, session, n, body);
  final at = host.now();
  final next = _record(session, {
    'step': n,
    'grade': grade,
    'attempt': attempt,
    'forced': false,
    'via': via,
    'feedback': feedback,
    'at': at,
  }, at);
  final after = deriveSteps(session.events())[n - 1];
  final data = <String, Object?>{
    'step': n,
    'grade': grade,
    'feedback': feedback,
    'attempt': attempt,
    'can_force': after.canForce,
    'via': via,
    'next_step': next,
  };
  if (n == _postmortemStep && grade == 'pass') {
    data['cards'] = await buildCards(
      host.deps.cardTools,
      session,
      host.deps.answers()[session.slug]!.entries,
      dryRun: host.deps.cardsDryRun,
    );
    host.end(session, 'done');
  }
  return data;
}
