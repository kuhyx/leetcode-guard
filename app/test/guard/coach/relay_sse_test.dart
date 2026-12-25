import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:leetcode_guard/guard/coach/relay_sse.dart';
import 'package:leetcode_guard/guard/coach/relay_stop.dart';
import 'package:test/test.dart';

import '../golden.dart';

/// What the fake server does with the next connection.
typedef Script = Future<void> Function(HttpResponse response);

Script says(String text, {bool close = true}) => (response) async {
  response.write(text);
  await response.flush();
  if (close) await response.close();
};

String block(String event, String data) => 'event: $event\ndata: $data\n\n';

Future<(Rtdb, List<String>)> fake(
  List<Script> scripts, {
  Duration read = const Duration(milliseconds: 400),
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final seen = <String>[];
  addTearDown(() => server.close(force: true));
  var token = 0;
  server.listen((r) {
    seen.add('${r.uri.queryParameters['auth']} ${r.headers.value('accept')}');
    r.response.bufferOutput = false;
    unawaited(scripts.removeAt(0)(r.response).catchError((_) {}));
  });
  final rtdb = Rtdb(
    'http://127.0.0.1:${server.port}',
    () async => 't${token++}',
    streamRead: read,
  );
  addTearDown(rtdb.close);
  return (rtdb, seen);
}

void main() {
  test('events across reconnects, with the backoffs of Python', () async {
    final log = catchLog();
    final (rtdb, seen) = await fake([
      says(''),
      (r) async {
        r.statusCode = 500;
        await r.close();
      },
      says(block('keep-alive', 'null')),
      says(block('put', '[1]')),
      says(block('put', 'junk')),
      // Silence past the read timeout.
      says(block('keep-alive', 'null'), close: false),
      says(
        block('keep-alive', 'null') +
            block('put', '{"data": {"a": 1}}') +
            block('patch', '{"path": "/x", "data": 2}') +
            block('auth_revoked', '"expired"'),
        close: false,
      ),
      says(block('put', '{"path": null, "data": 3}')),
      says(block('cancel', 'null'), close: false),
    ]);
    final pauses = <double>[];
    final got = <List<Object?>>[];
    final events = listen(
      rtdb,
      'req',
      StopSignal(),
      sleep: (s) async => pauses.add(s),
    );
    await expectLater(
      events.forEach((e) => got.add([e.kind, e.path, e.data])),
      throwsA(isA<StreamCancelledError>()),
    );
    expect(got, [
      [
        'put',
        '/',
        {'a': 1},
      ],
      ['patch', '/x', 2],
      ['put', 'None', 3],
    ]);
    expect(pauses, [1, 2, 5, 10, 30, 30]);
    expect(seen.first, 't0 text/event-stream');
    expect(seen.length, 9);
    expect(log, contains('stream req: token expired, reconnecting'));
    expect(log, contains('stream req dropped: STREAM req: ReadTimeout'));
    expect(log, contains('stream req: closed before any event; retry in 1s'));
  });

  test('stop ends between events and after closing a quiet one', () async {
    catchLog();
    final (rtdb, _) = await fake([
      says(block('put', '{}') + block('put', '{}'), close: false),
      says(block('keep-alive', 'null'), close: false),
      says('', close: false),
    ], read: const Duration(seconds: 20));
    final first = StopSignal();
    var count = 0;
    await for (final _ in listen(rtdb, 'a', first)) {
      count++;
      first.set();
    }
    expect(count, 1);
    // A keep-alive after the stop ends it too.
    final second = StopSignal();
    final quiet = listen(rtdb, 'b', second).toList();
    second.set();
    expect(await quiet, isEmpty);
    final third = StopSignal();
    final open = listen(rtdb, 'c', third).toList();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    third.set();
    rtdb.close();
    expect(await open, isEmpty);
    expect(await listen(rtdb, 'd', third).toList(), isEmpty);
  });

  test('the pause ends as soon as stop is set', () async {
    catchLog();
    final (rtdb, _) = await fake([says('')]);
    final stop = StopSignal();
    final done = listen(rtdb, 'a', stop).toList();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    stop.set();
    expect(await done, isEmpty);
  });
}
