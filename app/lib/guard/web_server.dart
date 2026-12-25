/// The read-only status API on 127.0.0.1:8771 (`_web_server.py`), which
/// steam-backlog-enforcer and screen-locker read.
///
/// `GET` only: no route mints a credit, settles a day or unlocks anything. It
/// publishes facts, never hours. The process also hosts the heartbeat listener
/// (`attempt_server.dart`); losing that port never affects this API.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/attempt_server.dart';
import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/off_days.dart';
import 'package:leetcode_guard/guard/postmortem_view.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solved_today.dart';
import 'package:leetcode_guard/guard/web_theory.dart';
import 'package:leetcode_guard/guard/web_wire.dart';

/// 8770 is screen-locker's, 8772 the lock's nudge bell.
const int webPort = 8771;

const _notFound =
    'not found - this server serves /api/status, /api/health, '
    '/api/theory and /api/postmortems';

/// The listener and its four routes.
class WebServer {
  /// Prepares without binding. Port 0 picks a free one; [curriculum] is the
  /// shipped `curriculum.json`.
  ///
  /// Throws [ArgumentError] for a [host] that is not loopback: the API has no
  /// authentication.
  new(
    this.files, {
    required this.curriculum,
    this.host = '127.0.0.1',
    int port = webPort,
    this.keyPath = defaultKeyPath,
    this.clock = DateTime.now,
    this.attempts,
  }) : _wanted = port {
    final address = InternetAddress.tryParse(host);
    if (host != 'localhost' &&
        !(host.startsWith('127.') && (address?.isLoopback ?? false))) {
      throw ArgumentError(
        'Refusing to bind $host: the status API is loopback-only',
      );
    }
  }

  /// Where everything is read.
  final GuardFiles files;

  /// The path of the curriculum file.
  final String curriculum;

  /// The loopback address to bind.
  final String host;

  /// The path of the signing key.
  final String keyPath;

  /// The server's clock.
  final DateTime Function() clock;

  /// The heartbeat listener, only so that health can say whether it is up.
  final AttemptServer? attempts;

  final int _wanted;
  final _open = <Socket>{};
  ServerSocket? _server;

  /// The bound port, or null when not listening.
  int? get port => _server?.port;

  /// Binds and serves in the background. Throws [SocketException] when the
  /// port is taken: without this API the process has no purpose.
  Future<void> start() async {
    final server = await ServerSocket.bind(
      host == 'localhost' ? InternetAddress.loopbackIPv4 : host,
      _wanted,
    );
    // A failed accept must not end the process.
    server.handleError(_lost).listen(_accept);
    _server = server;
  }

  /// Closes the port and every open connection. Safe to call again.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close();
    for (final socket in _open.toList()) {
      socket.destroy();
    }
    _open.clear();
  }

  void _lost(Object error) => guardLog('status API: connection lost: $error');

  void _accept(Socket socket) {
    _open.add(socket);
    final got = <int>[];
    var answered = false;
    Future<void> take({required bool ended}) async {
      if (answered) return;
      try {
        final reply = webAnswer(got, ended: ended, now: clock(), page: _page);
        if (reply == null) return;
        answered = true;
        socket.add(reply);
        await socket.close();
      } on Object catch (error, trace) {
        // One bad request drops its connection and nothing else.
        answered = true;
        guardLog('status API: request failed: $error\n$trace');
      }
      socket.destroy();
      _open.remove(socket);
    }

    socket.listen(
      (chunk) {
        if (!answered) got.addAll(chunk);
        unawaited(take(ended: false));
      },
      onDone: () => unawaited(take(ended: true)),
      onError: (Object error) {
        _lost(error);
        socket.destroy();
        _open.remove(socket);
      },
    );
  }

  WebPage? _page(String path) => switch (path) {
    '/api/status' => _json('status', _status),
    '/api/theory' => _json('theory', _theory),
    '/api/postmortems' => _json(
      'postmortems',
      () => postmortemsPayload(files.tutor),
    ),
    '/api/health' => _json('health', _health),
    _ => (HttpStatus.notFound, 'text/plain', utf8.encode(_notFound)),
  };

  /// A 500 names the payload for the failures Python catches; any other one
  /// hangs up, as an uncaught exception does there.
  WebPage? _json(String name, Json Function() build) {
    try {
      final body = utf8.encode(plainJson(build()));
      return (HttpStatus.ok, 'application/json', body);
    } on Object catch (error, trace) {
      guardLog('Failed to build the $name payload: $error\n$trace');
      if (error
          case IOException() ||
              FormatException() ||
              TypeError() ||
              ArgumentError()) {
        return (
          HttpStatus.internalServerError,
          'text/plain',
          utf8.encode('$name error - see the journal for leetcode-guard-web'),
        );
      }
      return null;
    }
  }

  Json _status() {
    final answer = solvedToday(
      now: clock(),
      ledgerPath: files.ledger,
      keyPath: keyPath,
    );
    final off = OffDays.read(files);
    final day = Day.local(clock());
    return {
      'leetcode': {
        'solved_today': answer.solved,
        'solves_today': answer.count,
        'checked': answer.checked,
        'settled_by_credit': answer.settledByCredit,
        // Live, never ledger state: on a stood-down day one solve earns.
        'gate_off': off.isFree(day) || off.standsDown(day),
        'reason': answer.reason,
      },
    };
  }

  Json _theory() => theoryPayload(
    files: files,
    key: HmacKey.read(keyPath),
    curriculum: Curriculum.load(curriculum),
    now: clock(),
  );

  Json _health() => {
    'ok': true,
    'service': 'leetcode-guard-web',
    'attempts_listener': attempts?.up ?? false,
  };
}

/// Runs the API and the heartbeat listener until [interrupt] (Ctrl+C) speaks,
/// and gives the process's exit code: 1 when the API's port is taken.
Future<int> serveWeb(
  GuardFiles files, {
  required String curriculum,
  int port = webPort,
  int beats = attemptPort,
  Stream<Object?>? interrupt,
}) async {
  // Display only and fail-open: a taken beat port is a warning in start().
  final attempts = AttemptServer(files, port: beats);
  await attempts.start();
  final server = WebServer(
    files,
    curriculum: curriculum,
    port: port,
    attempts: attempts,
  );
  try {
    await server.start();
  } on SocketException catch (error) {
    guardLog('cannot serve the status API on 127.0.0.1:$port: $error');
    await attempts.stop();
    return 1;
  }
  await (interrupt ?? ProcessSignal.sigint.watch()).first;
  await server.stop();
  await attempts.stop();
  // While it is down the consumers read the ledger themselves, so say it.
  guardLog('leetcode-guard status API stopped by interrupt');
  return 0;
}
