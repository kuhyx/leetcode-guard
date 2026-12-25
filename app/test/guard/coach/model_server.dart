import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

/// One request a [ModelServer] got.
typedef Seen = ({
  String method,
  String path,
  Map<String, String> headers,
  String body,
});

/// A model server of a test, on a free port of this PC.
class ModelServer {
  new _(this._server);

  /// Starts one that answers with the status and text of [answer].
  static Future<ModelServer> start(
    Future<(int, String)> Function(HttpRequest request, String body) answer,
  ) async {
    final http = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => http.close(force: true));
    final server = ModelServer._(http);
    http.listen((request) async {
      final body = await utf8.decodeStream(request);
      final headers = <String, String>{};
      request.headers.forEach((name, all) => headers[name] = all.join(', '));
      server.seen.add((
        method: request.method,
        path: request.uri.path,
        headers: headers,
        body: body,
      ));
      final (status, text) = await answer(request, body);
      request.response
        ..statusCode = status
        ..headers.set('location', '/elsewhere')
        ..add(utf8.encode(text));
      await request.response.close();
    });
    return server;
  }

  final HttpServer _server;

  /// What came in.
  final List<Seen> seen = [];

  /// Its address.
  String get url => 'http://127.0.0.1:${_server.port}/';

  /// Runs [body] with every HTTP connection going to this server.
  Future<T> standIn<T>(Future<T> Function() body) => HttpOverrides.runZoned(
    body,
    createHttpClient: (_) =>
        _Rerouted().createHttpClient(null)
          ..connectionFactory = (uri, proxyHost, proxyPort) =>
              Socket.startConnect('127.0.0.1', _server.port),
  );
}

/// The real client, inside a zone that replaces it.
class _Rerouted extends HttpOverrides;

/// Asks a backend what the golden [row] asked and compares everything.
Future<void> expectChat(
  Future<LocalReply> Function(
    List<ChatMessage> messages, {
    JsonCall post,
    Clock clock,
  })
  ask,
  Json row,
) async {
  final messages = switch (row['messages']) {
    {'unit': final String unit, 'count': final int count} => [
      {'role': 'user', 'content': unit * count},
    ],
    final Object? list => [
      for (final one in list! as List) (one as Json).cast<String, String>(),
    ],
  };
  final seen = <String, Object?>{};
  final times = [1500, 4000].iterator;
  Json got;
  try {
    final reply = await ask(
      messages,
      post: (url, payload, timeout) async {
        seen.addAll({
          'url': url,
          if ((row['seen']! as Json).containsKey('payload'))
            'payload': jsonEncode(payload),
          'timeout': timeout.inMicroseconds / 1e6,
        });
        return row['data']! as Json;
      },
      clock: () => Duration(milliseconds: (times..moveNext()).current),
    );
    got = {
      'ok': {
        'text': reply.text,
        'seconds': reply.seconds,
        'tokens': reply.promptTokens,
        'via': reply.via,
        'model': reply.model,
      },
    };
  } on ModelDown catch (error) {
    got = {'error': error.kind, 'text': '$error'};
  } on ContextOverflow catch (error) {
    got = {'error': 'ContextOverflowError', 'text': '$error'};
  }
  expect(got, row['got'], reason: '${row['data']}');
  final asked = {...row['seen']! as Json};
  if (asked['payload'] case final String text) {
    asked['payload'] = jsonEncode(jsonDecode(text));
  }
  expect(seen, asked);
}
