/// The coaching chat: the CLI's opus session, one per problem
/// (`leetcode_coach/relay/chat.py`).
///
/// It opens with `/leetcode <slug>` (which loads SKILL.md and arms the
/// no-solution Stop gate), then every turn is `claude -p --resume`. Each call
/// carries this session's `LEETCODE_COACH_LOG` in the child's env only, so
/// the Stop hook reads the right log while one relay serves every session.
///
/// On a usage limit the session continues on the local model with the history
/// so far, and stays there. When that is down too the turn fails
/// `claude_unavailable` with the limit's reason and reset time.
///
/// Replies come back raw: the caller strips and logs the rung marker after it
/// has logged the turn's own events.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/coach/claude_cli.dart';
import 'package:leetcode_guard/guard/coach/free_chain.dart';
import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart' show pyStrip;
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;

/// The longest one coach turn may take, in seconds.
const double turnTimeoutS = 240;

/// A whole request; a coach turn gets what is left of it.
const double requestCapS = 280;

/// A turn with less time than this left is not started.
const double minTurnS = 15;

final _resets = RegExp(
  'resets$pythonSpace+([^\\n]+?)$pythonSpace*(?=\\n|(?![\\s\\S]))',
  caseSensitive: false,
  unicode: true,
);

final _cards = RegExp('```cards$pythonSpace*\\n(.*?)```', dotAll: true);

/// One `claude -p` turn ([askClaude]).
typedef CoachAsk = Future<Json> Function(
  List<String> args,
  String prompt, {
  Duration? timeout,
  Map<String, String> env,
});

/// The free chain ([askFree]).
typedef LocalChat = Future<LocalReply> Function(
  List<ChatMessage> messages, {
  Duration timeout,
});

/// `local_coach.LocalCoach`: the local model's side of one session.
abstract interface class LocalTurns {
  /// The next reply to [text] that passes the no-solution gate.
  Future<String> respond(String text);
}

/// `LocalCoach.start`, then its `chat` and `leak_guard` set.
typedef LocalStart = LocalTurns Function({
  required String statement,
  required List<ChatMessage> history,
  required Future<LocalReply> Function(List<ChatMessage> messages) chat,
  required List<String> Function(String reply, List<String> userTexts)
  leakGuard,
});

/// The coaching model (`LEETCODE_MODEL`, default opus).
String coachModel([Map<String, String>? environment]) {
  final named = (environment ?? Platform.environment)['LEETCODE_MODEL'];
  return named == null || named.isEmpty ? 'opus' : named;
}

Map<String, String> _env(Session session) => {
  'LEETCODE_COACH_LOG': session.log,
  if (session.cluster case final name? when name.isNotEmpty)
    'LEETCODE_COACH_CLUSTER': name,
};

/// The reply without its ```` ```cards ```` block (`local_cards.split_cards`).
String _display(String reply) {
  final match = _cards.firstMatch(reply);
  if (match == null) return reply;
  return pyStrip(reply.replaceRange(match.start, match.end, ''));
}

/// Runs turns for whichever session is live.
class CoachChat implements CoachVoice {
  /// Binds the claude call and the free chain (OmniRoute, then Ollama).
  new({
    required this._startLocal,
    this._ask = askClaude,
    this._localChat = askFree,
    this._model,
    double Function()? monotonicS,
  }) : monotonicS = monotonicS ?? (() => monotonic().inMicroseconds / 1e6);

  final LocalStart _startLocal;
  final CoachAsk _ask;
  final LocalChat _localChat;
  final String? _model;

  /// The clock of [deadline], in seconds.
  final double Function() monotonicS;

  /// When the running request hits [requestCapS] (set by `Coach.handle`).
  double deadline = double.infinity;

  /// Starts the clock of a new request.
  void startRequest() => deadline = monotonicS() + requestCapS;

  /// Seconds this turn may take; `model_error` when too few are left.
  double budget() {
    final left = deadline - monotonicS();
    if (left < minTurnS) {
      throw const CoachError(
        'The PC ran out of time for this turn; send it again.',
        code: 'model_error',
        retry: true,
      );
    }
    return left < turnTimeoutS ? left : turnTimeoutS;
  }

  Duration _budget() => Duration(microseconds: (budget() * 1e6).round());

  Future<LocalReply> _bounded(List<ChatMessage> messages) =>
      _localChat(messages, timeout: _budget());

  @override
  Future<String> open(Session session) =>
      _claude(session, '/leetcode ${session.slug}', resume: false);

  @override
  Future<String> turn(Session session, String text) => session.local
      ? _local(session, text)
      : _claude(session, text, resume: true);

  Future<String> _claude(
    Session session,
    String text, {
    required bool resume,
  }) async {
    final args = ['--model', _model ?? coachModel()];
    if (session.claudeId case final id? when resume && id.isNotEmpty) {
      args.addAll(['--resume', id]);
    }
    final reply = await _ask(
      args,
      text,
      timeout: _budget(),
      env: _env(session),
    );
    if (isLimitHit(reply)) {
      final said = reply['result'];
      final reason = _truthy(said) ? pythonStr(said) : 'usage limit';
      guardLog('claude usage limit ($reason): coaching on locally');
      session.local = true;
      return await _local(session, text, reason: reason);
    }
    final sid = reply['session_id'];
    if (reply['is_error'] == true || sid is! String || sid.isEmpty) {
      final said = reply['_stderr'];
      guardLog('coach turn failed: ${_truthy(said) ? said : reply}');
      throw const CoachError(
        'The coach did not answer; send it again.',
        code: 'model_error',
        retry: true,
      );
    }
    session.claudeId = sid;
    final raw = reply.containsKey('result') ? pythonStr(reply['result']) : '';
    session.history.addAll([
      {'role': 'user', 'content': text},
      {'role': 'assistant', 'content': raw},
    ]);
    return raw;
  }

  Future<String> _local(Session session, String text, {String? reason}) async {
    try {
      final coach = switch (session.localCoach) {
        final LocalTurns running => running,
        _ => _startLocal(
          statement: switch (session.statement) {
            final read? when read.isNotEmpty => read,
            _ => session.slug,
          },
          history: session.history,
          chat: _bounded,
          leakGuard: session.gate.leaks,
        ),
      };
      session.localCoach = coach;
      return _display(await coach.respond(text));
    } on ModelDown catch (error) {
      throw _down(error, reason);
    } on ContextOverflow catch (error) {
      throw _down(error, reason);
    } on IOException catch (error) {
      throw _down(error, reason);
    }
  }

  CoachError _down(Object error, String? reason) {
    guardLog('local model could not answer either: $error');
    final why = reason ?? 'claude usage limit';
    return CoachError(
      'Claude is out of quota and the local model is down.',
      code: 'claude_unavailable',
      extra: {'reason': why, 'resets_at': _resets.firstMatch(why)?.group(1)},
    );
  }
}

bool _truthy(Object? value) => switch (value) {
  null || false || 0 || '' => false,
  final List<Object?> list => list.isNotEmpty,
  final Map<Object?, Object?> map => map.isNotEmpty,
  _ => true,
};
