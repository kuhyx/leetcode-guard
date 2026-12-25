import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import 'model_server.dart';

void main() {
  final all = golden('coach_local_backend').cast<Json>();
  Iterable<Json> rows(String kind) => all.where((row) => row['kind'] == kind);

  test('drops the thinking as Python does', () {
    for (final row in rows('think')) {
      final text = row['text']! as String;
      expect(stripThink(text), row['out'], reason: jsonEncode(text));
    }
  });

  test('estimates tokens by characters', () {
    for (final row in rows('estimate')) {
      final messages = [
        for (final size in (row['sizes']! as List).cast<int>())
          {'role': 'user', 'content': '\u{1f600}' * size},
      ];
      expect(estimateTokens(messages), row['out']);
    }
  });

  test('asks Ollama as Python does', () async {
    for (final row in rows('chat')) {
      await expectChat(askOllama, row);
    }
  });

  test('knows whether the model is loaded', () async {
    for (final row in rows('loaded')) {
      final loaded = await modelLoaded(
        post: (url, payload, timeout) async {
          final seen = [url, payload, timeout.inMicroseconds / 1e6];
          expect(seen, row['seen']);
          return row['data']! as Json;
        },
      );
      expect(loaded, row['out']);
    }
  });

  test('finds the games on the graphics card', () async {
    for (final row in rows('hogs')) {
      final hogs = await gpuHogs(
        run: (program, arguments, {environment, cwd, timeout}) async {
          expect([program, ...arguments], row['command']);
          expect((environment, cwd, timeout), (null, null, null));
          return (code: 0, out: row['smi']! as String, err: '');
        },
      );
      expect([
        for (final (:name, :mib) in hogs) [name, mib],
      ], row['out']);
    }
  });

  test('refuses any address but Ollama', () async {
    for (final row in rows('refuse')) {
      final text = (row['got']! as Json)['text'];
      await expectLater(
        ollamaJson(row['url']! as String, null, const Duration(seconds: 1)),
        throwsA(isA<FormatException>().having((e) => e.message, 'why', text)),
      );
    }
  });

  test('sends the question over HTTP', () async {
    final server = await ModelServer.start((request, body) async {
      return (200, '{"message": {"content": "Hint ż"}}');
    });
    final reply = await server.standIn(
      () => askOllama([
        {'role': 'user', 'content': 'ż'},
      ]),
    );
    expect(reply.text, 'Hint ż');
    expect(await server.standIn(modelLoaded), isFalse);
    final [post, get] = server.seen;
    expect((post.method, post.path), ('POST', '/api/chat'));
    expect(post.headers['content-type'], 'application/json');
    expect(post.headers['content-length'], '${post.body.length}');
    expect(post.body, contains(r'"content": "\u017c"'));
    expect((get.method, get.path, get.body), ('GET', '/api/ps', ''));
  });

  group('without a good answer', () {
    const second = Duration(seconds: 1);

    Matcher down(String kind, String text) => throwsA(
      isA<ModelDown>()
          .having((e) => e.kind, 'kind', kind)
          .having((e) => '$e', 'text', text),
    );

    test('an error status, and a redirect is not followed', () async {
      final server = await ModelServer.start(
        (request, body) async => (body == '{}' ? 302 : 500, ''),
      );
      await expectLater(
        sendJson(server.url, {}, second),
        down('HTTPError', 'HTTP Error 302: Found'),
      );
      await expectLater(
        sendJson(server.url, null, second),
        down('HTTPError', 'HTTP Error 500: Internal Server Error'),
      );
      expect(server.seen, hasLength(2));
    });

    test('nobody listens', () async {
      final socket = await ServerSocket.bind('127.0.0.1', 0);
      final url = 'http://127.0.0.1:${socket.port}/';
      await socket.close();
      await expectLater(
        sendJson(url, {}, second),
        down('URLError', '<urlopen error [Errno 111] Connection refused>'),
      );
    });

    test('a connection that breaks', () async {
      final socket = await ServerSocket.bind('127.0.0.1', 0);
      addTearDown(socket.close);
      socket.listen((one) => unawaited(one.close()));
      await expectLater(
        sendJson('http://127.0.0.1:${socket.port}/', null, second),
        throwsA(
          isA<ModelDown>().having((e) => e.kind, 'kind', 'ConnectionError'),
        ),
      );
    });

    test('a failure without a system error', () async {
      await expectLater(
        HttpOverrides.runZoned(
          () => sendJson('http://127.0.0.1/', null, second),
          createHttpClient: (_) => _Broken(),
        ),
        down('URLError', '<urlopen error odd>'),
      );
    });

    test('too late', () async {
      final never = Completer<(int, String)>();
      final server = await ModelServer.start((request, body) => never.future);
      await expectLater(
        sendJson(server.url, {}, const Duration(milliseconds: 200)),
        down('TimeoutError', 'timed out'),
      );
      never.complete((200, '{}'));
    });

    test('no JSON object', () async {
      final server = await ModelServer.start(
        (request, body) async => (200, body == '{}' ? '[1]' : 'oops'),
      );
      for (final payload in [<String, Object?>{}, null]) {
        await expectLater(
          sendJson(server.url, payload, second),
          throwsFormatException,
        );
      }
    });
  });
}

class _Broken implements HttpClient {
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      throw const SocketException('odd');

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
