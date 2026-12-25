import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:leetcode_guard/guard/snapshot_rtdb.dart';
import 'package:test/test.dart';

import 'golden.dart';

class _Reader implements RemoteStore {
  final calls = <String>[];

  @override
  Future<List<String>> listDirectory(String path) async {
    calls.add('list $path');
    return ['a'];
  }

  @override
  Future<String?> getFileText(String path) async {
    calls.add('get $path');
    return 'text';
  }

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async => fail('writes are not delegated');

  @override
  Future<void> deleteFile(String path, {String message = ''}) async =>
      calls.add('delete $path $message');

  @override
  Future<bool> canAccessRemote() async => true;

  @override
  void close() => calls.add('close');
}

/// A database on this machine that answers [status] with [reply].
Future<(HttpServer, List<(Uri, String, String)>)> _serve(
  int status,
  String reply,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final seen = <(Uri, String, String)>[];
  server.listen((request) async {
    final body = await utf8.decodeStream(request);
    seen.add((request.uri, request.method, body));
    request.response.statusCode = status;
    request.response.write(reply);
    await request.response.close();
  });
  return (server, seen);
}

SilentStore _store(
  String url, {
  RemoteStore? reader,
  Duration timeout = const Duration(seconds: 5),
}) => SilentStore(
  url,
  () async => 'tok',
  timeout: timeout,
  reader: reader ?? _Reader(),
);

void main() {
  test('writes as Python does', () async {
    for (final row in golden('snapshot_rtdb')) {
      if (row case {
        'slashes': final String slashes,
        'path': final String path,
        'text': final String text,
        'status': final int status,
        'reply': final String reply,
        'url': final String url,
        'body': final String body,
        'error': final String? error,
      }) {
        final (server, seen) = await _serve(status, reply);
        final origin = 'http://127.0.0.1:${server.port}';
        String? said;
        try {
          await _store('$origin$slashes')
              .putFileText(path, text, message: 'ignored');
        } on FirebaseSyncError catch (failure) {
          said = failure.message;
        }
        expect(said, error);
        final (uri, method, sent) = seen.single;
        expect(method, 'PUT');
        expect(uri.path, Uri.parse(url).path);
        expect(uri.queryParameters, {'auth': 'tok', 'print': 'silent'});
        expect(sent, body);
      } else {
        fail('bad row $row');
      }
    }
  });

  test('a redirect stored nothing', () async {
    final (server, _) = await _serve(307, '');
    await expectLater(
      _store('http://127.0.0.1:${server.port}')
          .putFileText('a', 'b', message: ''),
      throwsA(isA<FirebaseSyncError>()),
    );
  });

  test('a network failure never shows the token', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close(force: true);
    await expectLater(
      _store('http://127.0.0.1:$port').putFileText('a/b', 'c', message: ''),
      throwsA(
        isA<FirebaseSyncError>().having(
          (e) => e.message,
          'message',
          'network error writing a/b: SocketException',
        ),
      ),
    );
  });

  test('a silent database times out', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((socket) => addTearDown(socket.destroy));
    await expectLater(
      _store(
        'http://127.0.0.1:${server.port}',
        timeout: const Duration(milliseconds: 100),
      ).putFileText('a', 'c', message: ''),
      throwsA(
        isA<FirebaseSyncError>().having(
          (e) => e.message,
          'message',
          'network error writing a: TimeoutException',
        ),
      ),
    );
  });

  test('everything else goes to the signed-in client', () async {
    final reader = _Reader();
    final store = _store('http://unused', reader: reader);
    expect(await store.listDirectory('d'), ['a']);
    expect(await store.getFileText('f'), 'text');
    await store.deleteFile('f', message: 'm');
    expect(await store.canAccessRemote(), isTrue);
    store.close();
    expect(reader.calls, ['list d', 'get f', 'delete f m', 'close']);
  });

  test('takes the token of a signed-in client', () {
    final client = FirebaseRestClient(
      databaseUrl: 'https://db',
      auth: FirebaseTokenProvider(
        apiKey: 'key',
        store: InMemoryCredentialStore(),
      ),
    );
    addTearDown(client.close);
    final store = silentStoreFor(
      client,
      databaseUrl: 'https://db',
      timeout: const Duration(seconds: 1),
    );
    expect(store.reader, same(client));
    expect(store.idToken, client.auth.idToken);
    expect(catchLog(), isEmpty);
  });
}
