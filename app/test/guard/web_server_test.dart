import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/web_server.dart';
import 'package:leetcode_guard/guard/web_wire.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

/// 2026-12-24 12:00 UTC, as in the golden script.
final _now = DateTime.utc(2026, 12, 24, 12);

String _pathOf(GuardFiles home, String name) => switch (name) {
  'guard_ledger' => home.ledger,
  'difficulty' => home.difficulty,
  'pool_cache' => home.pool,
  'theory_phase' => home.phase,
  'unit_finish' => home.unitFinish,
  'curriculum' => '${home.home}/curriculum.json',
  _ => '${home.tutor}/$name.json',
};

/// Sends [request] and reads until the server closes, without version and time.
Future<String> _ask(int port, String request) async {
  final link = await Socket.connect(InternetAddress.loopbackIPv4, port);
  final reply = <int>[];
  final done = Completer<void>();
  link
    ..listen(
      reply.addAll,
      onDone: done.complete,
      // A refusal may close with part of the request unread.
      onError: (Object _) => done.complete(),
    )
    ..add(latin1.encode(request));
  await link.close();
  await done.future.timeout(const Duration(seconds: 30));
  link.destroy();
  return latin1
      .decode(reply)
      .replaceFirst(RegExp(r'Server: [^\r]*'), 'Server: S')
      .replaceFirst(RegExp(r'Date: [^\r]*'), 'Date: D');
}

/// Files whose ledger cannot even be named, to make a builder fail.
class _Failing extends GuardFiles {
  const new(super.home, this.failure);

  final Object failure;

  @override
  String get ledger => Error.throwWithStackTrace(failure, StackTrace.current);
}

Future<WebServer> _serve(GuardFiles home, {String? key}) async {
  final server = WebServer(
    home,
    curriculum: '${home.home}/curriculum.json',
    keyPath: key ?? '${home.home}/key',
    port: 0,
    clock: () => _now,
  );
  await server.start();
  addTearDown(server.stop);
  return server;
}

void main() {
  test('answers byte for byte as Python does', () async {
    catchLog();
    final cases = golden('web_server').cast<Map<String, dynamic>>();
    for (final (index, row) in cases.indexed) {
      final home = tempHome();
      (row['files'] as Map<String, dynamic>).forEach(
        (name, text) => put(_pathOf(home, name), text as String),
      );
      put('${home.home}/key', row['key'] as bool ? 'secret' : ' \n');
      if (row['off'] as bool) {
        final day = Day.local(_now).key;
        put(home.freeDays, {
          day: {
            'id': day,
            'fields': {
              'state': ['free', '2026-08-01T10:00:00.000Z-0000-pc'],
            },
            'deleted': false,
          },
        });
      }
      final server = await _serve(home);
      final key = '${home.home}/key';
      for (final pair in row['exchange'] as List<dynamic>) {
        final [request as String, expected as String] = pair as List<dynamic>;
        var reply = await _ask(server.port!, request);
        if (reply.contains(home.ledger) || reply.contains(key)) {
          final [head, body] = reply.split('\r\n\r\n');
          expect(head, contains('Content-Length: ${body.length}'));
          final masked = body
              .replaceAll(home.ledger, 'LEDGER')
              .replaceAll(key, 'KEY');
          reply =
              '${head.replaceFirst(RegExp(r'Length: \d+'), 'Length: N')}'
              '\r\n\r\n$masked';
        }
        final label = request.length > 80 ? request.substring(0, 80) : request;
        expect(reply, expected, reason: '$index ${jsonEncode(label)}');
      }
      await server.stop();
    }
  });

  test('sends the date and its own name', () async {
    final server = await _serve(tempHome());
    final link = await Socket.connect('127.0.0.1', server.port!);
    link.write('GET /api/health HTTP/1.1\r\n\r\n');
    final reply = await utf8.decoder.bind(link).join();
    expect(reply, contains('\r\nServer: leetcode-guard-web\r\n'));
    expect(reply, contains('\r\nDate: ${HttpDate.format(_now)}\r\n'));
    link.destroy();
  });

  test('a request in pieces is answered once it is complete', () {
    List<int>? answer(String got) => webAnswer(
      latin1.encode(got),
      ended: false,
      now: _now,
      page: (_) => (200, 'text/plain', [65]),
    );
    expect(answer('GET /'), isNull);
    expect(answer('GET / HTTP/1.1\r\n'), isNull);
    expect(answer('GET / HTTP/1.1\r\nHost'), isNull);
    expect(latin1.decode(answer('GET / HTTP/1.1\r\n\r\n')!), endsWith('\nA'));
  });

  for (final (failure, status) in [
    (const FileSystemException('gone'), 500),
    (const FormatException('bad'), 500),
    (ArgumentError('bad'), 500),
    (StateError('bug'), null),
  ]) {
    test('a payload failing with $failure', () async {
      final log = catchLog();
      final home = tempHome();
      put('${home.home}/key', 'secret');
      final server = await _serve(_Failing(home.home, failure));
      final reply = await _ask(
        server.port!,
        'GET /api/status HTTP/1.1\r\n\r\n',
      );
      expect(log.single, startsWith('Failed to build the status payload'));
      if (status == null) return expect(reply, isEmpty);
      expect(
        reply,
        'HTTP/1.0 500 Internal Server Error\r\nServer: S\r\nDate: D\r\n'
        'Content-Type: text/plain; charset=utf-8\r\n'
        'Content-Length: 53\r\n\r\n'
        'status error - see the journal for leetcode-guard-web',
      );
    });
  }

  test('a post-mortem read that hits an Error answers null', () async {
    final log = catchLog();
    final keep = guardLog;
    // The line about the stray file is where this read is made to fail.
    guardLog = (line) =>
        line.startsWith('skipping') ? throw StateError('bug') : keep(line);
    final home = tempHome();
    put('${home.tutor}/postmortems/maths/unit.json', '{}');
    final server = await _serve(home);
    final reply = await _ask(
      server.port!,
      'GET /api/postmortems HTTP/1.1\r\n\r\n',
    );
    expect(reply, startsWith('HTTP/1.0 200 OK'));
    expect(reply, endsWith('\r\n\r\n{"postmortems": null}'));
    expect(log.single, startsWith('post-mortem view failed'));
  });

  test('a failure outside a payload drops only its connection', () async {
    final log = catchLog();
    var broken = true;
    final home = tempHome();
    final server = WebServer(
      home,
      curriculum: '',
      port: 0,
      clock: () => broken ? throw StateError('no clock') : _now,
    );
    await server.start();
    addTearDown(server.stop);
    const request = 'GET /api/health HTTP/1.1\r\n\r\n';
    expect(await _ask(server.port!, request), isEmpty);
    expect(log.single, startsWith('status API: request failed'));
    broken = false;
    expect(await _ask(server.port!, request), startsWith('HTTP/1.0 200'));
  });

  test('stop closes open connections and may be repeated', () async {
    final server = await _serve(tempHome());
    final link = await Socket.connect('127.0.0.1', server.port!);
    final closed = link.drain<void>();
    link.write('GET /api/health HTTP/1.1\r\n');
    await link.flush();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await server.stop();
    await server.stop();
    expect(server.port, isNull);
    await closed.timeout(const Duration(seconds: 5));
    link.destroy();
  });

  test('a client that resets is only logged', () async {
    final log = catchLog();
    final server = await _serve(tempHome());
    final link = await Socket.connect('127.0.0.1', server.port!);
    link.write('GET ');
    await link.flush();
    // SO_LINGER of zero: closing sends a reset, not an end.
    link
      ..setRawOption(RawSocketOption(1, 13, (Uint8List(8)..[0] = 1)))
      ..destroy();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(log.single, startsWith('status API: connection lost'));
  });

  test('binds loopback only', () async {
    for (final host in ['0.0.0.0', '192.168.1.2', '127.evil.example', '::1']) {
      expect(
        () => WebServer(tempHome(), curriculum: '', host: host),
        throwsArgumentError,
      );
    }
    final server = WebServer(
      tempHome(),
      curriculum: '',
      host: 'localhost',
      port: 0,
    );
    await server.start();
    expect(server.port, isPositive);
    await server.stop();
  });

  test('serves until interrupted, with the heartbeat listener', () async {
    final log = catchLog();
    final free = await ServerSocket.bind('127.0.0.1', 0);
    final port = free.port;
    await free.close();
    final interrupt = StreamController<Object?>();
    final run = serveWeb(
      tempHome(),
      curriculum: '',
      port: port,
      beats: 0,
      interrupt: interrupt.stream,
    );
    var reply = '';
    while (reply.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      try {
        reply = await _ask(port, 'GET /api/health HTTP/1.1\r\n\r\n');
      } on SocketException catch (error) {
        log.add('not up yet: $error');
      }
    }
    expect(reply, contains('"attempts_listener": true'));
    interrupt.add(null);
    expect(await run, 0);
    expect(log.last, 'leetcode-guard status API stopped by interrupt');
  });

  test('a taken port is an error exit', () async {
    final log = catchLog();
    final taken = await ServerSocket.bind('127.0.0.1', 0);
    addTearDown(taken.close);
    expect(
      await serveWeb(tempHome(), curriculum: '', port: taken.port, beats: 0),
      1,
    );
    expect(log.single, startsWith('cannot serve the status API'));
  });
}
