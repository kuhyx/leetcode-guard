import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/coach/relay_done.dart';
import 'package:leetcode_guard/guard/coach/relay_http.dart';
import 'package:leetcode_guard/guard/coach/relay_lane.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

const _now = 1792771488000;

Map<String, Object?> _chat(String? after) {
  final lines = {
    'm0001': {'text': 'zażółć \u2028 \x7f'},
    'm0002': {'text': 'b'},
  };
  return {
    for (final MapEntry(:key, :value) in lines.entries)
      if (after == null || key.compareTo(after) > 0) key: value,
  };
}

/// Closes with a reset, not a goodbye (Linux `SO_LINGER` of zero).
Future<void> _reset(int port, String sent) async {
  final socket = await Socket.connect('127.0.0.1', port);
  socket.add(utf8.encode(sent));
  await socket.flush();
  await Future<void>.delayed(const Duration(milliseconds: 20));
  final linger = Int32List.fromList([1, 0]).buffer.asUint8List();
  socket
    ..setRawOption(RawSocketOption(1, 13, linger))
    ..destroy();
  await Future<void>.delayed(const Duration(milliseconds: 50));
}

Future<RelayHttp> _server({Map<String, Object?> Function()? state}) async {
  final home = tempHome();
  final done = DoneMap('${home.home}/done.jsonl', () => _now);
  final api = RelayHttp(
    lane: Lane((_) async => {}, done, clockMs: () => _now),
    state:
        state ??
        () => {
          'schema': 1,
          'session': null,
          'steps': <Object?>[],
          'rev': 3,
          'f': 1.5,
        },
    chatAfter: _chat,
    heartbeat: () => {
      'beat': _now,
      'started': _now - 5,
      'state_rev': 3,
      'version': 1,
    },
  );
  await api.start('127.0.0.1', 0);
  addTearDown(api.stop);
  return api;
}

Future<String> _send(int port, List<String> parts, {bool end = true}) async {
  final socket = await Socket.connect('127.0.0.1', port);
  final got = socket.fold(<int>[], (all, chunk) => all..addAll(chunk));
  for (final part in parts) {
    socket.add(utf8.encode(part.replaceAll('{port}', '$port')));
    await socket.flush();
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  if (end) await socket.close();
  final answer = utf8.decode(await got);
  socket.destroy();
  return answer;
}

(int?, String) _split(String answer) {
  if (answer.isEmpty) return (null, '');
  final end = answer.indexOf('\r\n\r\n');
  return (int.parse(answer.split(' ')[1]), answer.substring(end + 4));
}

void main() {
  test('answers every request as Python does', () async {
    catchLog();
    final api = await _server();
    for (final row in golden('coach_relay_http')) {
      final {'send': String sent, 'status': status, 'body': body} =
          row as Map<String, dynamic>;
      final (got, text) = _split(await _send(api.port!, [sent]));
      expect((got, text), (status, body), reason: sent);
    }
  });

  test('sends the headers and reads a request that comes in pieces', () async {
    catchLog();
    final api = await _server();
    final get = await _send(api.port!, [
      'GET /coach/state HT',
      'TP/1.1\nHost: localhost:{port}\n\n',
    ], end: false);
    expect(get, startsWith('HTTP/1.0 200 OK\r\n'));
    expect(get, contains('\r\nContent-Type: application/json\r\n'));
    expect(get, contains('\r\nCache-Control: no-store\r\n'));
    expect(get, isNot(contains('Access-Control')));

    const body = '{"rid": "bad"}';
    const head =
        'POST $relayRequestsPath HTTP/1.1\r\nHost: localhost:{port}\r\n'
        'Content-Type: application/json\r\nContent-Length: 14'
        '\r\n\r\n';
    final post = await _send(api.port!, [
      head,
      body.substring(0, 4),
      body.substring(4),
    ], end: false);
    expect(post, contains('the rid is not a ULID'));
    // A body cut short is read as far as it came.
    final short = await _send(api.port!, [head, body.substring(0, 4)]);
    expect(short, contains('not JSON'));
  });

  test('refuses other methods, junk and headers without an end', () async {
    final log = catchLog();
    final api = await _server();
    final port = api.port!;
    expect(
      await _send(port, ['OPTIONS /coach/state HTTP/1.1\r\n\r\n']),
      startsWith('HTTP/1.0 501 '),
    );
    expect(await _send(port, ['junk\r\n\r\n']), startsWith('HTTP/1.0 400 '));
    expect(await _send(port, []), isEmpty);
    expect(
      await _send(port, [
        'GET /coach/state HTTP/1.1\r\nHost: localhost:{port}',
      ]),
      startsWith('HTTP/1.0 200 '),
    );
    expect(
      await _send(port, ['GET /${'a' * 70000}'], end: false),
      startsWith('HTTP/1.0 431 '),
    );
    expect(log, isEmpty);
  });

  test('a crash in one request drops only that connection', () async {
    final log = catchLog();
    final api = await _server(state: () => throw StateError('boom'));
    const get = 'GET /coach/state HTTP/1.1\r\nHost: localhost:{port}\r\n\r\n';
    expect(await _send(api.port!, [get]), isEmpty);
    expect(log.single, contains('request failed: Bad state: boom'));
    expect(api.port, isNotNull);
  });

  test('stopping closes the connections still open', () async {
    final api = await _server();
    final socket = await Socket.connect('127.0.0.1', api.port!);
    socket.add(utf8.encode('GET '));
    await socket.flush();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final closed = socket.drain<void>();
    await api.stop();
    await closed;
    socket.destroy();
    expect(api.port, isNull);
    await api.stop();
  });

  test('a client that resets the connection is logged, not fatal', () async {
    final log = catchLog();
    final api = await _server(state: () => {'big': 'x' * 20000000});
    await _reset(api.port!, 'GET ');
    await _reset(
      api.port!,
      'GET /coach/state HTTP/1.1\r\nHost: localhost:${api.port}\r\n\r\n',
    );
    expect(log, isNotEmpty);
    final after = await _send(api.port!, [
      'GET /coach/chat HTTP/1.1\r\nHost: localhost:{port}\r\n\r\n',
    ]);
    expect(after, startsWith('HTTP/1.0 200 '));
  });
}
