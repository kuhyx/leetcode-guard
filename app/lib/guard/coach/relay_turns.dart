/// Session start, chat, hint, reveal and run-code
/// (DOCS-coach-relay.md 2).
///
/// Every user line is logged and shown before the model is asked. Code is
/// refused while step 2 is neither passed nor forced, checked before the phase
/// gate: the gate's own auto-open must not skip the user's choice to force.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/coach/fetch_problem.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/relay_steps.dart';
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// The refusal of code before step 2 is done.
const lockedMessage =
    'Code waits until step 2 (requirements) is passed or forced.';

/// What the chat says for a failed run.
const runErrors = {
  'timeout': 'Your code ran past its time limit.',
  'node_missing': 'node is not installed on the PC.',
  'no_examples': 'No examples could be read from the statement.',
  'syntax': 'Your code does not parse (SyntaxError).',
};

/// `(title, statement)` from LeetCode; null when unavailable.
Future<(String, String)?> fetchStatement(
  String slug, {
  Future<Json?> Function(String slug) fetch = fetchProblem,
}) async {
  final Json? question;
  try {
    question = await fetch(slug);
  } on Exception catch (error) {
    guardLog('could not fetch $slug: $error');
    return null;
  }
  if (question == null || !hasStatement(question)) {
    guardLog('$slug is unknown or premium-only');
    return null;
  }
  return (pythonStr(question['title']), renderProblem(question, 'javascript'));
}

/// The phase gate for one session's log, built directly (never `open`).
PhaseGate gateFor(CoachHost host, String log, String slug) => PhaseGate(
  log: host.deps.logAt(log),
  toolbox: host.deps.box(),
  source: () async => slug,
  rules: host.deps.gateRules,
);

/// The session's statement, fetched again if a restart lost it.
Future<String?> sessionStatement(CoachHost host, Session session) async {
  if (session.statement == null) {
    if (await host.deps.fetch(session.slug) case (_, final String text)) {
      session.statement = text;
      session.gate.known = text;
    }
  }
  return session.statement;
}

String _sid(DateTime local, Random random) {
  String two(int value) => '$value'.padLeft(2, '0');
  final day =
      '${'${local.year}'.padLeft(4, '0')}${two(local.month)}${two(local.day)}';
  final clock = '${two(local.hour)}${two(local.minute)}${two(local.second)}';
  final token = random.nextInt(0x10000).toRadixString(16).padLeft(4, '0');
  return '$day-$clock-$token';
}

/// Opens a session for `body.slug`: the coach's opener first.
Future<Json> startSession(
  CoachHost host,
  Request request, {
  Random? random,
}) async {
  final live = host.session;
  if (live != null && live.ended == null) {
    throw const CoachError(
      'A session is already live; end it first.',
      code: 'session_live',
    );
  }
  final slug = pythonStr(request.body['slug']);
  if (!host.deps.answers().containsKey(slug)) {
    throw CoachError(
      '$slug has no answer key: only the cluster problems are coached here.',
      code: 'no_answer_key',
    );
  }
  final fetched = await host.deps.fetch(slug);
  final now = host.now();
  final local = DateTime.fromMillisecondsSinceEpoch(now);
  final sid = _sid(local, random ?? Random.secure());
  final log = host.deps.logPath(
    slug,
    DateTime(local.year, local.month, local.day),
  );
  final session = Session(
    sid: sid,
    slug: slug,
    title: fetched?.$1 ?? slug,
    url: 'https://leetcode.com/problems/$slug/',
    cluster: host.deps.clusterOf(slug),
    log: log,
    started: now,
    transport: request.transport,
    dev: request.dev,
    gate: host.gateFor(log, slug),
    statement: fetched?.$2,
  );
  session.gate.known = session.statement;
  final raw = await host.chat.open(session);
  session.logEvent('session_start', {
    'source': 'app',
    'transport': request.transport,
    'dev': request.dev,
    'slug': slug,
    'at': now,
  });
  final (key, _) = _reply(host, session, raw, 'chat');
  host.session = session;
  return {'session': sid, 'msg': key};
}

void _user(CoachHost host, Session session, String kind, String text) {
  final now = host.now();
  session
    ..logEvent('chat', {'role': 'kuhy', 'kind': kind, 'text': text, 'at': now})
    ..add('kuhy', kind, text, now);
}

/// Logs the reply's rung, strips it, shows and logs the reply.
(String, String?) _reply(
  CoachHost host,
  Session session,
  String raw,
  String kind,
) {
  final (_, rung) = session.gate.rules.splitRung(raw);
  final clean = session.gate.afterReply(raw);
  final now = host.now();
  session.logEvent('chat', {
    'role': 'coach',
    'kind': kind,
    'text': clean,
    'at': now,
  });
  return (session.add('coach', kind, clean, now), rung);
}

String _prefixed(Session session, String text) {
  if (session.notes.isEmpty) return text;
  final notes = session.notes.join('\n');
  session.notes.clear();
  return '$notes\n\n$text';
}

/// Whether the relay's own step 2 is passed or forced.
bool codeOpen(Session session) => deriveSteps(session.events())[1].done;

Never _refuse(CoachHost host, Session session, String note) {
  session.add(
    'system',
    'refused',
    pyStrip('$lockedMessage\n$note'),
    host.now(),
  );
  throw CoachError(lockedMessage, code: 'phase_locked', extra: {'note': note});
}

/// One chat turn; `hint` and `reveal` typed alone are those kinds.
Future<Json> chatTurn(CoachHost host, Session session, String text) async {
  final word = pyStrip(text);
  if (word == 'hint' || word == 'reveal') {
    _user(host, session, word, word);
    host.publish();
    if (word == 'hint') {
      final raw = await host.chat.turn(session, _prefixed(session, word));
      final (key, rung) = _reply(host, session, raw, word);
      return {'msg': key, 'rung': rung};
    }
    await session.gate.screen(word); // logs `reveal`, as the REPL does
    session.notes.clear();
    final raw = await host.chat.turn(session, word);
    final (key, _) = _reply(host, session, raw, word);
    host.end(session, 'reveal');
    return {'msg': key};
  }
  final isCode =
      regexVerdict(word) ?? await looksLikeCode(host.deps.models, word);
  _user(host, session, 'chat', text);
  if (isCode && !codeOpen(session)) {
    _refuse(host, session, await session.gate.refusalNote());
  }
  final (:sent, :note) = await session.gate.screen(text, isCode: isCode);
  if (sent == null) _refuse(host, session, note);
  if (note.isNotEmpty) session.add('system', 'grade', note, host.now());
  host.publish();
  final raw = await host.chat.turn(session, _prefixed(session, sent));
  final (key, _) = _reply(host, session, raw, 'chat');
  return {'msg': key};
}

String _example(Json r) =>
    'example ${pythonStr(r['n'])}: got ${pythonStr(r['got'])}, '
    'expected ${pythonStr(r['expected'])}';

/// Runs the user's JavaScript against the statement's examples.
Future<Json> runUserCode(CoachHost host, Session session, String code) async {
  if (!codeOpen(session)) {
    _refuse(host, session, await session.gate.refusalNote());
  }
  session.logEvent('code', {'via': 'run', 'at': host.now()});
  final statement = await sessionStatement(host, session) ?? '';
  final result = await host.deps.runCode(code, statement);
  final lines = [
    if (result['examples'] case final List<Object?> examples)
      for (final row in examples)
        if (row case final Map<String, Object?> r) _example(r),
  ];
  if (result['error'] case final Object error
      when error != false && error != '' && error != 0) {
    final name = pythonStr(error);
    lines.add(runErrors[name] ?? name);
  }
  session.add('system', 'run', lines.join('\n'), host.now());
  return result;
}
