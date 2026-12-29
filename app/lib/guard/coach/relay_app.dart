/// The relay assembled: backend, lane, loopback API, phone link, ticker.
///
/// Every wait is injectable so the end-to-end test runs at test speed: the
/// 3 s pace, the Accepted ticker, the heartbeat and the rescan. The phone
/// link connects beside the rest and retries with backoff, so a Firebase
/// outage at boot never delays the desktop.
///
/// [runRelay] runs until SIGTERM or
/// SIGINT, let the running request finish, exit 0. The phone path signs in as
/// crdt_sync app `leetcode_coach_relay`; `$LEETCODE_COACH_RTDB_URL` skips the
/// sign-in (tests). The process must `exit` with the code it gets.
library;

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:leetcode_guard/guard/coach/relay_chat.dart';
import 'package:leetcode_guard/guard/coach/relay_coach.dart';
import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/relay_done.dart';
import 'package:leetcode_guard/guard/coach/relay_grading.dart';
import 'package:leetcode_guard/guard/coach/relay_host.dart';
import 'package:leetcode_guard/guard/coach/relay_http.dart';
import 'package:leetcode_guard/guard/coach/relay_lane.dart';
import 'package:leetcode_guard/guard/coach/relay_phone.dart';
import 'package:leetcode_guard/guard/coach/relay_phone_turn.dart';
import 'package:leetcode_guard/guard/coach/relay_probe.dart';
import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:leetcode_guard/guard/coach/relay_stop.dart';
import 'package:leetcode_guard/guard/coach/relay_turns.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/firebase_session.dart';
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;
import 'package:leetcode_guard/guard/login.dart';

/// The seconds between two looks of the Accepted ticker.
const double tickS = 5;

/// The pauses after one, two, ... failed sign-ins.
const List<double> connectBackoffS = [5, 30, 120, 300];

/// What the fake RTDB gets as an id token (it takes any non-empty one).
const fakeIdToken = 'relay-test';

/// How long a sign-in request may stay silent.
const _signInTimeout = Duration(seconds: 15);

/// How long a stop waits for the running request.
const _laneJoin = Duration(seconds: 300);

/// `relay.turns` and `relay.grading`, as the backend calls them.
const relayFlow = CoachFlow(
  start: startSession,
  chat: chatTurn,
  runCode: runUserCode,
  gradeStep: gradeStep,
  gateFor: gateFor,
);

/// All the parts, and the loops that run them.
class Relay {
  /// Builds everything; nothing runs until [start].
  new(
    this.deps, {
    int? port,
    double paceSeconds = paceS,
    this.tickEvery = tickS,
    this.beatEvery = heartbeatS,
    this.rescanEvery = rescanS,
  }) : started = deps.clockMs(),
       coach = Coach(deps),
       _wanted = port ?? relayPort() {
    final done = DoneMap('${deps.stateDir}/requests_done.jsonl', deps.clockMs);
    lane = Lane(coach.handle, done, clockMs: deps.clockMs, pace: paceSeconds);
    server = RelayHttp(
      lane: lane,
      state: coach.state,
      chatAfter: coach.chatAfter,
      heartbeat: heartbeat,
    );
  }

  /// The seams.
  final CoachDeps deps;

  /// Unix milliseconds of the start.
  final int started;

  /// The session backend.
  final Coach coach;

  /// The shared queue.
  late final Lane lane;

  /// The loopback API.
  late final RelayHttp server;

  /// The seconds between two Accepted ticks.
  final double tickEvery;

  /// The seconds between two heartbeats.
  final double beatEvery;

  /// The seconds between two rescans.
  final double rescanEvery;

  /// Set when the relay is to stop.
  final StopSignal stopSignal = StopSignal();

  /// The phone link, once signed in.
  PhoneLink? phone;

  final int _wanted;
  Future<void>? _lane;

  /// The bound loopback port (tests bind port 0).
  int get port => server.port!;

  /// `{"beat", "started", "state_rev", "busy"?, "version"}` (beat in ms).
  Json heartbeat() => {
    'beat': deps.clockMs(),
    'started': started,
    'state_rev': coach.rev,
    'version': relayVersion,
    if (lane.busy != null) 'busy': lane.busy,
  };

  /// Runs one loop; its crash is logged and ends only that loop, as a
  /// thread's would.
  Future<void> _spawn(String name, Future<void> Function() loop) async {
    try {
      await loop();
    } on Object catch (error, stack) {
      guardLog('relay loop $name died: $error\n$stack');
    }
  }

  Future<void> _tick() async {
    while (!stopSignal.isSet) {
      await stopSignal.wait(durationOfSeconds(tickEvery));
      if (!stopSignal.isSet) await coach.tick();
    }
  }

  /// Serves the API, runs the lane and the Accepted ticker.
  ///
  /// Throws [SocketException] when the port is taken.
  Future<void> start() async {
    await server.start(relayHost, _wanted);
    _lane = _spawn('lane', () => lane.run(stopSignal));
    unawaited(_spawn('tick', _tick));
  }

  /// Mirrors into [rtdb] and takes the phone's requests from it.
  PhoneLink linkPhone(Rtdb rtdb) {
    final link = PhoneLink(
      rtdb,
      lane,
      coach,
      heartbeat: heartbeat,
      clockMs: deps.clockMs,
      beatEvery: beatEvery,
      rescanEvery: rescanEvery,
    )..attach();
    phone = link;
    unawaited(_spawn('rtdb-write', () => link.outbox.run(stopSignal)));
    unawaited(_spawn('rtdb-listen', () => link.listenRequests(stopSignal)));
    unawaited(_spawn('rtdb-tend', () => link.tend(stopSignal)));
    return link;
  }

  /// Keeps trying [make] (Firebase sign-in) with backoff, then links.
  Future<void> connectPhone(
    Future<Rtdb> Function() make, {
    Future<void> Function(double seconds)? wait,
  }) async {
    final pause = wait ?? (s) => stopSignal.wait(durationOfSeconds(s));
    var failures = 0;
    while (!stopSignal.isSet) {
      final Rtdb rtdb;
      try {
        rtdb = await make();
        // Sign-in fails a dozen ways (config, auth, network); each is an
        // outage to wait out, never a reason to stop the relay.
      } on Object catch (error, stack) {
        final last = connectBackoffS.length - 1;
        final delay = connectBackoffS[failures > last ? last : failures];
        failures++;
        guardLog(
          'RTDB not reachable; phone path retries in ${delay.round()}s: '
          '$error\n$stack',
        );
        await pause(delay);
        continue;
      }
      // A sign-in that ends after the stop links nothing.
      stopSignal.isSet ? rtdb.close() : linkPhone(rtdb);
      return;
    }
  }

  /// Stops taking requests, lets the running one finish, closes the port.
  Future<void> stop() async {
    stopSignal.set();
    lane.stop();
    phone?.outbox.wake();
    await server.stop();
    if (_lane case final running?) await completedWithin(running, _laneJoin);
    phone?.rtdb.close();
  }
}

/// The signed-in RTDB client, or the fake one the environment names.
Future<Rtdb> makeRtdb(
  GuardFiles? files, {
  Map<String, String>? environment,
  http.Client? network,
}) async {
  final url = relayRtdbUrl(environment);
  if (url != null) return Rtdb(url, () async => fakeIdToken);
  // Built only here: the fake needs no home folder, as in Python.
  final sessions = FirebaseSessions(
    files ?? GuardFiles.real(environment),
    TimedClient(network ?? http.Client(), _signInTimeout),
  );
  final client = await sessions.connect(relayAppName);
  return Rtdb(sessions.loadConfig().databaseUrl, client.auth.idToken);
}

List<Stream<Object?>> _processSignals() => [
  ProcessSignal.sigterm.watch(),
  ProcessSignal.sigint.watch(),
];

/// Runs the relay until one of [signals] (SIGTERM, SIGINT); the exit code.
///
/// [host], [startLocal] and [probe] are the parts other modules make.
/// [started] hears of the listening relay; [leetcode] is where a sign-in from
/// the phone is checked, LeetCode when not given.
Future<int> runRelay({
  required HostDeps host,
  required LocalStart startLocal,
  required LiveProbe probe,
  Map<String, String>? environment,
  GuardFiles? files,
  List<Stream<Object?>>? signals,
  void Function(Relay relay)? started,
  Uri? leetcode,
}) async {
  final relay = Relay(
    CoachDeps(
      host: host,
      flow: relayFlow,
      chat: CoachChat(startLocal: startLocal),
      probe: AcceptedProbe(probe),
      stateDir: relayStateDir(environment),
      clockMs: nowMs,
      signIn: (session, csrf) async {
        final kept = await keepCookies(
          (files ?? GuardFiles.real(environment)).config('cookies.json'),
          (session: session, csrf: csrf),
          address: leetcode,
        );
        return (kept.saved, kept.reason);
      },
    ),
    port: relayPort(environment),
  );
  final stopped = Completer<void>();
  final watched = [
    for (final signal in signals ?? _processSignals())
      signal.listen((_) {
        if (!stopped.isCompleted) stopped.complete();
      }),
  ];
  try {
    await relay.start();
    guardLog('coach relay on $relayHost:${relay.port}');
    unawaited(
      relay.connectPhone(() => makeRtdb(files, environment: environment)),
    );
    started?.call(relay);
    await stopped.future;
    await relay.stop();
    return 0;
  } on SocketException catch (error) {
    guardLog('the coach relay cannot listen: $error');
    return 1;
  } finally {
    for (final subscription in watched) {
      await subscription.cancel();
    }
  }
}
