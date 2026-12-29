// The fakes that the relay's tests share.
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// An in-memory RTDB with one-shot SSE streams.
class FakeRtdb {
  final Map<String, Object?> nodes = {};
  final List<String> calls = [];
  final List<HttpResponse> streams = [];
  bool cancel = false;
  late final HttpServer server;

  /// What stands at [path]: a value of its own, or a child of its parent.
  Object? at(String path) {
    if (nodes.containsKey(path)) return nodes[path];
    final cut = path.lastIndexOf('/');
    if (cut < 0) return null;
    final parent = at(path.substring(0, cut));
    return parent is Map<String, Object?>
        ? parent[path.substring(cut + 1)]
        : null;
  }

  String get url => 'http://127.0.0.1:${server.port}';

  /// Serves until the test ends.
  Future<void> start() async {
    await open();
    addTearDown(() => server.close(force: true));
  }

  /// Serves until [server] is closed (also outside a test).
  Future<void> open() async {
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen(_serve);
  }

  Future<void> _serve(HttpRequest request) async {
    final path = request.uri.path
        .replaceFirst('/leetcode-guard/coach-v2/', '')
        .replaceFirst('.json', '');
    final text = await utf8.decoder.bind(request).join();
    final answer = request.response;
    if (request.headers.value('accept') == 'text/event-stream') {
      answer
        ..headers.contentType = ContentType('text', 'event-stream')
        ..bufferOutput = false
        ..write(
          cancel
              ? 'event: cancel\ndata: null\n\n'
              : 'event: put\ndata: {"path":"/","data":'
                    '${jsonEncode(nodes['requests'])}}\n\n',
        );
      await answer.flush();
      streams.add(answer);
      return;
    }
    calls.add('${request.method} $path');
    if (request.headers.value('if-match') == 'null_etag' && at(path) != null) {
      answer.statusCode = HttpStatus.preconditionFailed;
      await answer.close();
      return;
    }
    if (request.method == 'PUT') nodes[path] = jsonDecode(text);
    if (request.method == 'PATCH') {
      final old = nodes[path];
      nodes[path] = <String, Object?>{
        if (old is Map<String, Object?>) ...old,
        ...jsonDecode(text) as Map<String, Object?>,
      };
    }
    answer.write(jsonEncode(request.method == 'GET' ? at(path) : null));
    await answer.close();
  }
}

Future<void> until(bool Function() done) async {
  for (var i = 0; i < 500 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(done(), isTrue);
}

/// The [n]th request id.
String rid(int n) => '01J${'$n'.padLeft(23, '0')}';
