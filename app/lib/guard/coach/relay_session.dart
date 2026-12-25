/// The live coaching session: what the log cannot hold, and its pointer file.
///
/// Steps, grades, rung and reveal are derived from the session log every time;
/// a [Session] adds the chat lines in display order, notes for the coach's
/// next turn and the Accepted probe. `live.json` points at the live session so
/// that a restarted relay, in either language, rebuilds it from the log.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/relay_steps.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// `local_coach.LocalCoach`, which only the coach's voice looks into.
typedef LocalVoice = Object;

/// One problem's coaching session.
class Session {
  /// A session that writes through [gate].
  new({
    required this.sid,
    required this.slug,
    required this.title,
    required this.url,
    required this.cluster,
    required this.log,
    required this.started,
    required this.transport,
    required this.dev,
    required this.gate,
    this.statement,
    this.claudeId,
    this.local = false,
  });

  /// Its id.
  final String sid;

  /// The problem.
  final String slug;

  /// The problem's title.
  final String title;

  /// The problem's page.
  final String url;

  /// The problem's cluster, if any.
  final String? cluster;

  /// The session log's path.
  final String log;

  /// Unix milliseconds of the start.
  final int started;

  /// `desktop` or `phone`.
  final String transport;

  /// The device that started it.
  final String dev;

  /// The phase gate of this log.
  final PhaseGate gate;

  /// The problem statement, once fetched.
  String? statement;

  /// The claude session id.
  String? claudeId;

  /// Whether the local model has taken over.
  bool local;

  /// Unix milliseconds of the end.
  int? ended;

  /// Why it ended.
  String? endReason;

  /// The chat lines by their `m0001` key.
  final Map<String, Json> chat = {};

  /// Grades waiting for the coach's next turn.
  final List<String> notes = [];

  /// The turns so far, for the local model.
  final List<Map<String, String>> history = [];

  /// The local model's side, once it has taken over.
  LocalVoice? localCoach;

  /// The last Accepted probe.
  String? probe;

  /// When it was made.
  int? probedAt;

  /// This session's log events (from its `session_start` on).
  List<Json> events() => gate.log.events();

  /// Appends one chat line (empty fields dropped); its `m0001` key.
  String add(String role, String kind, String text, int at) {
    final key = 'm${'${chat.length + 1}'.padLeft(4, '0')}';
    chat[key] = {
      if (role.isNotEmpty) 'role': role,
      if (kind.isNotEmpty) 'kind': kind,
      if (text.isNotEmpty) 'text': text,
      'at': at,
    };
    return key;
  }

  /// Appends [event] to the log with this session's sid and cluster.
  void logEvent(String event, [Json fields = const {}]) {
    gate.log.append(event, {
      'sid': sid,
      if (cluster case final name? when name.isNotEmpty) 'cluster': name,
      ...fields,
    });
  }

  /// The `session` block of the published state.
  Json info() => {
    'id': sid,
    'slug': slug,
    'title': title,
    'cluster': cluster,
    'url': url,
    'started': started,
    'ended': ended,
    'end_reason': endReason,
    // The gate's own source of a missing statement is the slug.
    'kind': gate.rules.isSql(gate.known ?? slug) ? 'sql' : 'algorithm',
  };
}

/// Writes the live pointer (atomically: a torn pointer loses the session).
void saveLive(String path, Session session, int rev) {
  final record = {
    'sid': session.sid,
    'slug': session.slug,
    'title': session.title,
    'url': session.url,
    'cluster': session.cluster,
    'started': session.started,
    'transport': session.transport,
    'dev': session.dev,
    'claude_id': session.claudeId,
    'local': session.local,
    'log': session.log,
    'rev': rev,
  };
  File(path).parent.createSync(recursive: true);
  final name = path.lastIndexOf('/') + 1;
  final dot = path.lastIndexOf('.');
  final stem = dot > name ? path.substring(0, dot) : path;
  File('$stem.tmp')
    ..writeAsStringSync(plainJson(record))
    ..renameSync(path);
}

int _ms(Json event) {
  final at = event['at'];
  if (at is int) return at;
  final time = parseIso(pythonStr(event['ts']));
  if (time != null) return time.microsecondsSinceEpoch ~/ 1000;
  guardLog('event without a usable time: ${event['ts']}');
  return 0;
}

/// The kind and text of the `system` chat line a step's grade shows as.
(String, String) gradeLine(Json event) {
  final step = _int(event['step']);
  final name = stepNames[step] ?? 'step';
  if (event['via'] == 'accepted') {
    return (
      'accepted',
      'Step 4 ($name): LeetCode shows an Accepted. Step 5 open.',
    );
  }
  if (event['forced'] == true) {
    final tries = pythonStr(event['attempt']);
    return ('grade', 'Step $step ($name): continued after $tries tries.');
  }
  final head =
      'Step $step ($name): ${pythonStr(event['grade'])} on try '
      '${pythonStr(event['attempt'])}.';
  final feedback = switch (event['feedback']) {
    null || false || 0 || '' => '',
    final value => pythonStr(value),
  };
  return ('grade', pyStrip('$head\n$feedback'));
}

/// `int()` of a JSON value; throws [FormatException] when it has none.
int _int(Object? value) => switch (value) {
  final int number => number,
  final double number when number.isFinite => number.toInt(),
  final bool flag => flag ? 1 : 0,
  final String text => int.parse(text.trim()),
  _ => throw FormatException('not a number: $value'),
};

Session? _pointed(
  Json raw,
  PhaseGate Function(String log, String slug) gateFor,
) {
  if (raw case {
    'sid': final String sid,
    'slug': final String slug,
    'title': final String title,
    'url': final String url,
    'cluster': final String? cluster,
    'started': final int started,
    'transport': final String transport,
    'dev': final String dev,
    'claude_id': final String? claudeId,
    'local': final bool local,
    'log': final String log,
  }) {
    return Session(
      sid: sid,
      slug: slug,
      title: title,
      url: url,
      cluster: cluster,
      log: log,
      started: started,
      transport: transport,
      dev: dev,
      gate: gateFor(log, slug),
      claudeId: claudeId,
      local: local,
    );
  }
  return null;
}

/// The session `live.json` points at, rebuilt from its log, and the saved
/// rev; null if there is none.
(Session, int)? restoreLive(
  String path,
  PhaseGate Function(String log, String slug) gateFor,
) {
  if (!File(path).existsSync()) return null;
  Session? session;
  var rev = 0;
  try {
    final bytes = File(path).readAsBytesSync();
    // Dart drops a byte order mark; Python finds no JSON behind one.
    if (bytes case [0xef, 0xbb, 0xbf, ...]) {
      throw const FormatException('Unexpected UTF-8 BOM');
    }
    if (decodeLine(utf8.decode(bytes)) case final Json raw) {
      rev = raw.containsKey('rev') ? _int(raw['rev']) : 0;
      session = _pointed(raw, gateFor);
    }
  } on FormatException catch (error) {
    guardLog('live session pointer $path is unusable: $error');
    return null;
  }
  if (session == null) {
    guardLog('live session pointer $path is unusable: a field is wrong');
    return null;
  }
  final events = session.events();
  if (events.isEmpty || events.first['sid'] != session.sid) {
    guardLog("live session ${session.sid} is not the log's latest");
    return null;
  }
  for (final event in events) {
    switch (event['event']) {
      case 'chat':
        final role = pythonStr(event['role']);
        final kind = pythonStr(
          event.containsKey('kind') ? event['kind'] : 'chat',
        );
        final text = pythonStr(event.containsKey('text') ? event['text'] : '');
        session.add(role, kind, text, _ms(event));
        session.history.add({
          'role': role == 'kuhy' ? 'user' : 'assistant',
          'content': text,
        });
      case 'grade':
        final (kind, text) = gradeLine(event);
        session.add('system', kind, text, _ms(event));
      case 'session_end':
        session
          ..ended = _ms(event)
          ..endReason = pythonStr(event['reason']);
    }
  }
  return (session, rev);
}
