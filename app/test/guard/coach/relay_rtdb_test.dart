import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:test/test.dart';

import '../golden.dart';

const short = Duration(milliseconds: 300);

Future<HttpServer> fake(void Function(HttpRequest, String body) answer) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen(
    (r) async => answer(r, await utf8.decodeStream(r)),
    onError: (_) {},
  );
  return server;
}

Rtdb client(HttpServer server, {Duration timeout = short}) {
  final rtdb = Rtdb(
    'http://127.0.0.1:${server.port}/',
    () async => 'tok en&',
    timeout: timeout,
    streamRead: timeout,
  );
  addTearDown(rtdb.close);
  return rtdb;
}

void reply(HttpRequest r, String body, [int status = 200]) {
  r.response
    ..statusCode = status
    ..write(body);
  unawaited(r.response.close());
}

Matcher fails(String message) =>
    throwsA(isA<RtdbError>().having((e) => '$e', 'message', message));

void main() {
  test('urls and SSE blocks are those of Python', () {
    final row = golden('coach_relay_url').single as Map<String, dynamic>;
    final rtdb = Rtdb('https://x.example.com///', () async => 't');
    addTearDown(rtdb.close);
    for (final [path, url] in (row['urls'] as List).cast<List<dynamic>>()) {
      expect(rtdb.url(path as String), url);
    }
    for (final [lines, want] in (row['blocks'] as List).cast<List<dynamic>>()) {
      final (event, data) = parseBlock((lines as List).cast<String>());
      expect([event, data], want);
    }
  });

  test('calls send the token, the body and follow a redirect', () async {
    final seen = <String>[];
    final server = await fake((r, body) {
      seen.add('${r.method} ${r.uri} $body');
      if (r.uri.path.endsWith('moved.json')) {
        r.response.headers.set('location', '/there.json?${r.uri.query}');
        reply(r, '', 307);
      } else {
        reply(r, r.method == 'GET' ? '{"a": "ż"}' : '');
      }
    });
    final rtdb = client(server);
    expect(await rtdb.get('state'), {'a': 'ż'});
    await rtdb.put('moved', 'ż');
    await rtdb.patch('chat', {'a/b': serverTime});
    await rtdb.delete('req/x');
    const at = '/leetcode-guard/coach-v2';
    const auth = 'auth=tok+en%26';
    expect(seen, [
      'GET $at/state.json?$auth ',
      'PUT $at/moved.json?$auth&print=silent "\\u017c"',
      'PUT /there.json?$auth&print=silent "\\u017c"',
      'PATCH $at/chat.json?$auth&print=silent {"a/b": {".sv": "timestamp"}}',
      'DELETE $at/req/x.json?$auth ',
    ]);
  });

  test('a failure names the method, path and status only', () async {
    final server = await fake((r, body) {
      if (r.uri.path.endsWith('denied.json')) return reply(r, '', 401);
      if (r.uri.path.endsWith('text.json')) return reply(r, 'no');
      if (r.uri.path.endsWith('loop.json')) {
        r.response.headers.set('location', r.uri.toString());
        return reply(r, '', 307);
      }
      // Anything else: no answer at all.
    });
    final rtdb = client(server);
    await expectLater(rtdb.get('denied'), fails('GET denied: HTTP 401'));
    await expectLater(rtdb.get('text'), fails('GET text: not JSON'));
    await expectLater(
      rtdb.delete('loop'),
      fails('DELETE loop: ConnectionError'),
    );
    await expectLater(rtdb.put('slow', 1), fails('PUT slow: ReadTimeout'));
    await expectLater(
      rtdb.stream('denied').toList(),
      fails('STREAM denied: HTTP 401'),
    );
    await expectLater(
      rtdb.stream('slow').toList(),
      fails('STREAM slow: ReadTimeout'),
    );
    rtdb.close();
    await expectLater(rtdb.get('x'), fails('GET x: ConnectionError'));
    await expectLater(
      rtdb.stream('x').toList(),
      fails('STREAM x: ConnectionError'),
    );
  });
}
