/// The phone's path: RTDB requests in, results, state, chat and heartbeat out
/// (DOCS-coach-relay.md 1).
///
/// Requests arrive over an SSE stream of `requests` and, as a backstop, a
/// rescan every [rescanS] and at start-up; both go through
/// [PhoneLink.consider], which answers a rid the done-map knows from the map
/// (re-PUT, never re-run) and queues the rest on the shared lane.
/// `requests/{rid}` goes 24 h after its result.
///
/// Writes only ever *enqueue* ([Outbox]): the lane never waits on Firebase,
/// so a hanging or down database never slows the desktop.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/relay_coach.dart';
import 'package:leetcode_guard/guard/coach/relay_done.dart';
import 'package:leetcode_guard/guard/coach/relay_lane.dart';
import 'package:leetcode_guard/guard/coach/relay_outbox.dart';
import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/relay_sse.dart';
import 'package:leetcode_guard/guard/coach/relay_stop.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;

/// The seconds between two heartbeats.
const double heartbeatS = 30;

/// The seconds between two rescans of `requests`.
const double rescanS = 60;

/// `(path segments, value)` for every node an event set.
List<(List<String>, Object?)> _pairs(Event event) {
  List<String> split(String path) => [
    for (final part in path.split('/'))
      if (part.isNotEmpty) part,
  ];
  final base = split(event.path);
  if (event.data case final Json data when event.kind == 'patch') {
    return [
      for (final MapEntry(:key, :value) in data.entries)
        ([...base, ...split(key)], value),
    ];
  }
  return [(base, event.data)];
}

/// `requests/{rid}/claim` of a request that this PC runs.
const claimPc = 'pc';

/// `requests/{rid}/claim` of a request that the phone took back.
const claimPhone = 'phone';

/// Mirrors the relay into RTDB and feeds RTDB requests to the lane.
class PhoneLink {
  /// Binds the database and the relay; [attach] starts mirroring.
  new(
    this.rtdb,
    this.lane,
    this.coach, {
    required this._heartbeat,
    required int Function() clockMs,
    this.beatEvery = heartbeatS,
    this.rescanEvery = rescanS,
  }) : _clock = clockMs;

  /// The database.
  final Rtdb rtdb;

  /// The shared queue.
  final Lane lane;

  /// The session backend.
  final Coach coach;

  final Json Function() _heartbeat;
  final int Function() _clock;

  /// The seconds between two heartbeats.
  final double beatEvery;

  /// The seconds between two rescans.
  final double rescanEvery;

  /// The pending writes.
  final Outbox outbox = Outbox();

  // The requests whose claim is being written right now.
  final Set<String> _claiming = {};

  // Which session's chat RTDB holds, and the line keys already sent.
  String? _sid;
  Set<String> _sent = {};

  /// Listens to the lane and the backend; then mirrors everything once.
  void attach() {
    lane.onResult.add(onResult);
    lane.onBusy.add((_) => beat());
    coach.listeners.add(onState);
    _sid = null;
    onState(coach.state(), coach.session);
  }

  /// PUTs the heartbeat (`beat` as a server timestamp).
  void beat() {
    final beat = {..._heartbeat(), 'beat': serverTime};
    outbox.put(
      'heartbeat',
      () => rtdb.put('heartbeat', beat),
      latest: 'heartbeat',
    );
  }

  /// `requests/{rid}/result` as a JSON string leaf.
  void putResult(String rid, Json result) {
    final text = unicodeJson(result);
    outbox.put('result', () => rtdb.put('requests/$rid/result', text));
  }

  /// A finished request: answered here if it came from the phone.
  void onResult(Request req, Json result) {
    if (req.transport == 'phone') putResult(req.rid, result);
  }

  /// Queues the chat lines, then `state`, then the heartbeat.
  void onState(Json state, Session? session) {
    final text = unicodeJson(state);
    final sid = session?.sid;
    if (sid != _sid) {
      outbox.put('chat reset', () => rtdb.delete('chat'));
      _sid = sid;
      _sent = {};
    }
    final fresh = <String, Object?>{
      for (final MapEntry(:key, :value) in (session?.chat ?? {}).entries)
        if (!_sent.contains(key)) key: value,
    };
    if (fresh.isNotEmpty) {
      outbox.put('chat', () => rtdb.patch('chat', fresh));
      _sent.addAll(fresh.keys);
    }
    outbox.put('state', () => rtdb.put('state', text), latest: 'state');
    beat();
  }

  /// Takes request [rid] for this PC and gives it as it stands now; null when
  /// it is the phone's, or cannot be taken yet (the next rescan asks again).
  ///
  /// The phone withdraws a request by writing the same node first, so a request
  /// runs here or is answered there, never both. The request is read after the
  /// claim: the phone may have put another one under this rid meanwhile.
  Future<Object?> _claimed(String rid) async {
    if (!_claiming.add(rid)) return null;
    try {
      final path = 'requests/$rid/claim';
      if (!await rtdb.putNew(path, claimPc) &&
          await rtdb.get(path) != claimPc) {
        return null;
      }
      final req = await rtdb.get('requests/$rid/req');
      if (req == null) await rtdb.delete(path);
      return req;
    } on RtdbError catch (error) {
      guardLog('could not claim phone request $rid: $error');
      return null;
    } finally {
      _claiming.remove(rid);
    }
  }

  /// One `requests/{rid}` node: answer, claim and queue, or leave it.
  Future<void> consider(String rid, Object? node) async {
    if (node is! Json ||
        !node.containsKey('req') ||
        node.containsKey('result')) {
      return;
    }
    if (!ridPattern.hasMatch(rid)) {
      guardLog('phone request with a bad rid ignored');
      return;
    }
    if (lane.done.get(rid) case final done?) {
      putResult(rid, done.result);
      return;
    }
    if (node['claim'] == claimPhone) return;
    final raw = await _claimed(rid);
    if (raw == null) return;
    // A sign-in holds LeetCode cookies: off the database before it runs.
    if (raw case {'kind': 'signin'}) {
      outbox.put('signin', () => rtdb.delete('requests/$rid/req'));
    }
    final Request req;
    try {
      req = parseRequest(raw is Json ? {...raw, 'rid': rid} : raw, 'phone');
    } on BadRidError catch (error) {
      guardLog('phone request $rid refused: ${error.message}');
      return;
    } on BadRequestError catch (error) {
      guardLog('bad phone request $rid: ${error.message}');
      final result = failureResult('bad_request', error.message, at: _clock());
      lane.finish(rid, 'phone', result);
      putResult(rid, result);
      return;
    }
    if (lane.submit(req) case final immediate?) putResult(rid, immediate);
  }

  /// Routes one SSE event under `requests`.
  void onEvent(Event event) {
    for (final (segments, value) in _pairs(event)) {
      switch (segments) {
        case [] when value is Json:
          final rids = value.keys.toList()..sort();
          for (final rid in rids) {
            unawaited(consider(rid, value[rid]));
          }
        case [final rid]:
          unawaited(consider(rid, value));
        case [final rid, 'req']:
          unawaited(consider(rid, {'req': value}));
      }
    }
  }

  /// Picks up anything the stream missed; drops answered nodes after 24 h.
  Future<void> rescan() async {
    final Object? nodes;
    try {
      nodes = await rtdb.get('requests');
    } on RtdbError catch (error) {
      guardLog('RTDB rescan failed: $error');
      return;
    }
    if (nodes is! Json) return;
    final now = _clock();
    for (final rid in nodes.keys.toList()..sort()) {
      final node = nodes[rid];
      await consider(rid, node);
      if (node is! Json || !node.containsKey('result')) continue;
      final done = lane.done.get(rid);
      if (done == null || now - done.at > dayMs) {
        outbox.put('cleanup', () => rtdb.delete('requests/$rid'));
      }
    }
  }

  /// The SSE loop; a cancelled stream leaves the rescans to carry on.
  Future<void> listenRequests(StopSignal stop) async {
    try {
      await listen(rtdb, 'requests', stop).forEach(onEvent);
    } on StreamCancelledError catch (error) {
      guardLog(
        'the requests stream was cancelled; rescans only now: ${error.message}',
      );
    }
  }

  /// Heartbeat every [beatEvery], rescan every [rescanEvery], until [stop].
  Future<void> tend(StopSignal stop) async {
    var sinceScan = rescanEvery;
    while (!stop.isSet) {
      if (sinceScan >= rescanEvery) {
        await rescan();
        sinceScan = 0;
      }
      beat();
      await stop.wait(durationOfSeconds(beatEvery));
      sinceScan += beatEvery;
    }
  }
}
