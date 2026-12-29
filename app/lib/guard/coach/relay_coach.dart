/// The session backend every request runs against
/// (DOCS-coach-relay.md 2-3).
///
/// One live session at a time. [Coach.handle] runs one validated request (the
/// lane already serialises; the coach's own lock also fences the Accepted
/// ticker), then republishes the state: `rev` moves only when something
/// visible changed, and listeners (the phone mirror) hear about it. Readers
/// (`GET /coach/state` and the heartbeat) take the published copy and never
/// wait for a model call in progress.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/relay_chat.dart';
import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_phone_turn.dart';
import 'package:leetcode_guard/guard/coach/relay_probe.dart';
import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/relay_steps.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;

/// Told the chat when step 4 passed by an Accepted.
const acceptedNote =
    '[app: step 4 passed, LeetCode shows an Accepted; step 5 open]';

/// The step that takes toolbox picks.
const _toolboxStep = 3;

/// The module functions of `relay.turns` and `relay.grading` that the
/// backend calls.
class CoachFlow {
  /// The five of them.
  const new({
    required this.start,
    required this.chat,
    required this.runCode,
    required this.gradeStep,
    required this.gateFor,
  });

  /// `turns.start`.
  final Future<Json> Function(CoachHost coach, Request req) start;

  /// `turns.chat`.
  final Future<Json> Function(CoachHost coach, Session session, String text)
  chat;

  /// `turns.run_code`.
  final Future<Json> Function(CoachHost coach, Session session, String code)
  runCode;

  /// `grading.grade_step`.
  final Future<Json> Function(CoachHost coach, Session session, Json body)
  gradeStep;

  /// `turns.gate_for`.
  final PhaseGate Function(CoachHost coach, String log, String slug) gateFor;
}

/// Everything the backend talks to; each one a test seam.
class CoachDeps {
  /// All of them.
  new({
    required this.host,
    required this.flow,
    required this.chat,
    required this.probe,
    required this.stateDir,
    required this.clockMs,
    this.signIn,
  });

  /// What grading and the turns reach.
  final HostDeps host;

  /// Grading and the turns.
  final CoachFlow flow;

  /// The coach's voice, bound to claude and the free chain.
  final CoachChat chat;

  /// The Accepted probe.
  final AcceptedProbe probe;

  /// Where `live.json` and the done-map live.
  final String stateDir;

  /// Unix milliseconds.
  final int Function() clockMs;

  /// Checks and keeps the sign-in the phone sent (`keepCookies`).
  final Future<(bool, String)> Function(String session, String csrf)? signIn;
}

/// Told the published state and its session.
typedef StateListener = void Function(Json state, Session? session);

/// The live session, its published state, and the request handlers.
class Coach implements CoachHost {
  /// Rebuilds the live session from `live.json` if there is one.
  new(this.parts) : livePath = '${parts.stateDir}/live.json' {
    final restored = restoreLive(livePath, gateFor);
    session = restored?.$1;
    rev = restored == null ? 0 : restored.$2 + 1;
    publish();
  }

  /// The seams.
  final CoachDeps parts;

  /// The live session's pointer file.
  final String livePath;

  /// Who hears of a changed state.
  final List<StateListener> listeners = [];

  /// Moves with every visible change.
  int rev = 0;

  String _seen = '';
  Json _state = {};
  Future<void> _last = Future<void>.value();

  @override
  Session? session;

  @override
  HostDeps get deps => parts.host;

  @override
  CoachVoice get chat => parts.chat;

  @override
  int now() => parts.clockMs();

  @override
  PhaseGate gateFor(String log, String slug) =>
      parts.flow.gateFor(this, log, slug);

  /// The published state (section 3).
  Json state() => _state;

  /// Chat lines after key [after] (all when null).
  Map<String, Json> chatAfter(String? after) => {
    for (final MapEntry(:key, :value) in (session?.chat ?? {}).entries)
      if (after == null || key.compareTo(after) > 0) key: value,
  };

  Json _build() {
    final live = session;
    if (live == null) {
      return {
        'schema': 1,
        'step': null,
        'rung': null,
        'revealed': false,
        'chat_count': 0,
        'session': null,
        'steps': <Object?>[],
      };
    }
    final events = live.events();
    final derived = deriveSteps(events);
    final current = openStep(derived);
    final step = live.ended != null || current == null ? null : current.n;
    return {
      'schema': 1,
      'step': step,
      'rung': currentRung(events),
      'revealed': isRevealed(events),
      'chat_count': live.chat.length,
      'session': live.info(),
      'steps': [
        for (final s in derived) stepView(s, live.probe, live.probedAt),
      ],
      if (step == _toolboxStep)
        'toolbox': [
          for (final e in deps.box().entries)
            {'name': e.name, 'properties': e.properties},
        ],
    };
  }

  @override
  void publish() {
    final body = _build();
    final seen = unicodeJson(body);
    if (seen == _seen) return;
    _seen = seen;
    rev++;
    _state = {...body, 'rev': rev};
    final live = session;
    if (live != null) saveLive(livePath, live, rev);
    for (final listener in listeners) {
      listener(_state, live);
    }
  }

  /// The live session [sid] names, or `not_live`.
  Session live(Object? sid) {
    final current = session;
    if (current == null || current.ended != null || current.sid != sid) {
      throw const CoachError(
        'That session is not the live one any more.',
        code: 'not_live',
      );
    }
    return current;
  }

  @override
  void end(Session session, String reason) {
    session
      ..logEvent('session_end', {'reason': reason, 'at': now()})
      ..ended = now()
      ..endReason = reason;
  }

  Future<Json> _dispatch(Request req) async {
    final body = req.body;
    if (req.kind == 'session_start') return await parts.flow.start(this, req);
    if (req.kind == 'signin') return await _signIn(body);
    final current = live(body['session']);
    switch (req.kind) {
      case 'session_end':
        end(current, 'ended');
        return {};
      case 'grade_step':
        return await parts.flow.gradeStep(this, current, body);
      case 'phone_turn':
        return takePhoneTurn(this, current, body);
      case 'run_code':
        return await parts.flow.runCode(this, current, pythonStr(body['code']));
      default:
        final text = switch (req.kind) {
          'hint' || 'reveal' => req.kind,
          _ => pythonStr(body['text']),
        };
        return await parts.flow.chat(this, current, text);
    }
  }

  /// `signin`: its `session` is LeetCode's cookie, not a coach session.
  Future<Json> _signIn(Json body) async {
    final keep = parts.signIn;
    final (ok, reason) = keep == null
        ? (false, 'this relay cannot keep a sign-in')
        : await keep(pythonStr(body['session']), pythonStr(body['csrf']));
    if (!ok) throw CoachError(reason, code: 'signin_refused', retry: true);
    guardLog('the LeetCode sign-in from the phone was saved');
    return {};
  }

  /// `with self.lock`: [body] runs after everything that asked before it.
  Future<T> _locked<T>(Future<T> Function() body) async {
    final before = _last;
    final done = Completer<void>();
    _last = done.future;
    await before;
    try {
      return await body();
    } finally {
      done.complete();
    }
  }

  /// Runs one request; its result (section 2).
  Future<Json> handle(Request req) => _locked(() async {
    parts.chat.startRequest();
    final Json data;
    try {
      data = await _dispatch(req);
    } on CoachError catch (error) {
      // An answer kuhy sees, not a crash; the journal says why too.
      guardLog('${req.kind} ${req.rid}: ${error.code} (${error.message})');
      publish();
      return failureResult(
        error.code,
        error.message,
        at: now(),
        retry: error.retry,
        extra: error.extra,
      );
    }
    publish();
    return okResult(data, at: now(), stateRev: rev);
  });

  /// Probes for step 4's Accepted, at most once a minute, off the lock.
  Future<void> tick() async {
    final current = session;
    if (current == null || current.ended != null) return;
    final step = openStep(deriveSteps(current.events()));
    if (step == null || step.n != implementStep) return;
    if (!parts.probe.due()) return;
    final status = await parts.probe.check(current.slug, current.started);
    await _locked(() async {
      if (!identical(session, current) || current.ended != null) return;
      current
        ..probe = status
        ..probedAt = now();
      if (status == probeAccepted) {
        final at = now();
        final event = <String, Object?>{
          'step': implementStep,
          'grade': 'pass',
          'attempt': 1,
          'forced': false,
          'via': 'accepted',
          'feedback': '',
          'at': at,
        };
        current.logEvent('grade', event);
        final (kind, text) = gradeLine(event);
        current
          ..add('system', kind, text, at)
          ..notes.add(acceptedNote);
      }
      publish();
    });
  }
}
