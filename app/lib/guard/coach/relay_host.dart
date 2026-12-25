/// What grading and the chat turns need from the session backend
/// (`leetcode_coach/relay/coach.py`): the members of `Coach` they use, and in
/// [HostDeps] its `Deps` plus the modules that ride along with them.
library;

import 'package:leetcode_guard/guard/coach/answer_key.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/relay_cards.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';

/// `relay.chat.CoachChat`, as the turns use it.
abstract interface class CoachVoice {
  /// The coach's opener for a new session.
  Future<String> open(Session session);

  /// The coach's answer to [text].
  Future<String> turn(Session session, String text);
}

/// The test seams of `relay.coach.Deps` that grading and turns reach, and the
/// module functions they call.
abstract interface class HostDeps {
  /// Who grades and judges (`Deps.ask` and the free chain).
  Models get models;

  /// The toolbox.
  Toolbox box();

  /// The answer key, by slug.
  Map<String, Answer> answers();

  /// `(title, statement)` of a problem; null when LeetCode gives none.
  Future<(String, String)?> fetch(String slug);

  /// Runs JavaScript against the statement's examples (`runcode.run`).
  Future<Json> runCode(String code, String statement);

  /// Whether step 5 only validates its cards.
  bool get cardsDryRun;

  /// Builds and delivers step 5's cards.
  CardTools get cardTools;

  /// What a phase gate asks of the other coach modules.
  GateRules get gateRules;

  /// The session log at [path] (`session_log`).
  GateLog logAt(String path);

  /// `session_log.log_path` of [slug] on the local [day].
  String logPath(String slug, DateTime day);

  /// `progress.cluster_of`.
  String? clusterOf(String slug);
}

/// The members of `relay.coach.Coach` that grading and turns use.
abstract interface class CoachHost {
  /// The test seams.
  HostDeps get deps;

  /// The coach's voice (`Coach.chat`).
  CoachVoice get chat;

  /// The live session, ended or not; null before the first.
  Session? get session;

  set session(Session? value);

  /// Unix milliseconds.
  int now();

  /// Rebuilds the published state.
  void publish();

  /// Closes [session]; it stays in the state, read-only.
  void end(Session session, String reason);

  /// A phase gate for one session's log (`turns.gateFor`).
  PhaseGate gateFor(String log, String slug);
}
