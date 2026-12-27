/// A turn that the phone answered while the PC was away
/// (DOCS-coach-relay.md 2, `phone_turn`).
///
/// It is told, never judged: the lines go into the chat and the log, and the
/// coach hears of them on its next turn. Nothing here grades, opens a step,
/// counts as code or ends a session; a step that the phone called right comes
/// as an ordinary `grade_step` and is graded here from the start.
library;

import 'package:leetcode_guard/guard/coach/local_prompt.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/files.dart';

/// The version in the heartbeat. From 2 on the relay claims a request before it
/// runs it and knows `phone_turn`, so the phone may take a request back.
const relayVersion = 2;

const _names = {
  'claude': 'Claude on the phone',
  'local': 'the small model on the phone',
};

/// Adds the turn in [body] to [session]; the key of the coach's line.
Json takePhoneTurn(CoachHost host, Session session, Json body) {
  final by = pythonStr(body['by']);
  final kind = pythonStr(body['kind']);
  final at = body['at']! as int;
  final said = kind == 'hint' ? 'hint' : pythonStr(body['text'] ?? '');
  final reply = splitRung(pythonStr(body['reply'])).$1;
  final shown = kind == 'hint' ? 'hint' : 'chat';
  void log(String role, String text) => session.logEvent('chat', {
    'role': role,
    'kind': shown,
    'text': text,
    'at': at,
    'via': 'phone-$by',
  });
  if (said.isNotEmpty && body['said'] != true) {
    log('kuhy', said);
    session.add('kuhy', shown, said, at);
  }
  log('coach', reply);
  final key = session.add('coach', shown, reply, at);
  final asked = said.isEmpty ? '' : 'kuhy wrote: $said\n';
  session.notes.add(
    '[app: while the PC was away ${_names[by]} answered. '
    '$asked${_names[by]} said: $reply]',
  );
  return {'msg': key};
}
