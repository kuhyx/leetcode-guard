import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:leetcode_guard/guard/firebase_session.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

const _app = 'leetcode_guard';
final _config = {
  'apiKey': 'made-up-key',
  'databaseUrl': 'https://db.invalid',
  'projectId': 'p',
  'uid': 'u',
  'email': 'a@b.invalid',
};

/// A fake identity service: refresh tokens named `good*` work.
MockClient _auth(List<String> calls) => MockClient((request) async {
  calls.add(request.url.host);
  final body = request.body;
  final ok = body.contains('good') || body.contains('right');
  if (!ok) return http.Response('{"error":{"message":"NO"}}', 400);
  return http.Response(
    jsonEncode({
      'id_token': 'id',
      'refresh_token': 'next',
      'expires_in': '3600',
      'idToken': 'id',
      'refreshToken': 'next',
      'expiresIn': '3600',
    }),
    200,
  );
});

String _session(String refresh) => jsonEncode({
  'id_token': 'i',
  'refresh_token': refresh,
  'expires_at': '2030-01-01T00:00:00+00:00',
});

void main() {
  final rows = golden('syncb_sessions').cast<Map<String, dynamic>>();
  late List<String> calls;
  late FirebaseSessions sessions;

  setUp(() {
    catchLog();
    calls = [];
    sessions = FirebaseSessions(tempHome(), _auth(calls));
  });

  void sibling(String app, String text, int age) {
    final path = sessions.cacheOf(app).path;
    put(path, text);
    File(path).setLastModifiedSync(DateTime(2026, 12, 20 - age));
  }

  void configure({String password = 'right\n'}) {
    put(sessions.configPath, _config);
    put('${sessions.configRoot}/crdt-sync/password', password);
  }

  test('a session is written and read as by Python', () async {
    final store = sessions.cacheOf(_app);
    for (final row in rows) {
      if (row['expires'] case final String expires) {
        await store.save(
          FirebaseCredentials(
            idToken: 'made-up-id ż',
            refreshToken: 'made-up-refresh',
            expiresAt: DateTime.parse(expires),
          ),
        );
        expect(File(store.path).readAsStringSync(), row['written']);
        expect(File(store.path).statSync().mode & 511, 384);
      } else {
        put(store.path, row['cache'] as String);
        final read = await store.load();
        final theirs = row['read'] as Map<String, dynamic>?;
        expect(read?.idToken, theirs?['id_token'], reason: '${row['cache']}');
        if (read != null) {
          expect(
            read.expiresAt,
            DateTime.parse(theirs!['expires_at'] as String).toUtc(),
          );
        }
      }
    }
    await store.clear();
    await store.clear();
    expect(await store.load(), isNull);
  });

  test(
    'a cached session needs no sign in, a missing one the password',
    () async {
      configure();
      await sessions.clientFor(_app);
      expect(calls, hasLength(1));
      await sessions.clientFor(_app);
      expect(calls, hasLength(1));
    },
  );

  test('unusable settings or password are a ConfigException', () async {
    final refused = throwsA(isA<ConfigException>());
    expect(sessions.loadConfig, refused);
    File(sessions.configPath)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([0xff]);
    expect(sessions.loadConfig, refused);
    put(sessions.configPath, _config);
    await expectLater(sessions.clientFor(_app), refused);
    for (final password in ['', 'PASTE_HERE']) {
      put('${sessions.configRoot}/crdt-sync/password', password);
      await expectLater(sessions.clientFor(_app), refused);
    }
    expect(calls, isEmpty);
  });

  test('a session is borrowed from the newest sibling that works', () async {
    configure(password: 'wrong');
    sibling(_app, 'broken', 0);
    sibling('broken', 'broken', 1);
    sibling('revoked', _session('bad'), 2);
    sibling('donor', _session('good'), 3);
    sibling('older', _session('good-too'), 4);
    put('${sessions.configRoot}/empty/other', '');
    await sessions.connect(_app);
    final ours = await sessions.cacheOf(_app).load();
    expect(ours?.refreshToken, 'next');
    // Ours is the newest cache, and its token is refused here.
    expect(await sessions.adoptSibling('x'), 'donor');
    expect(
      File(sessions.cacheOf('donor').path).readAsStringSync(),
      _session('good'),
    );
  });

  test('siblings of one age go by name', () async {
    configure();
    sibling('b', _session('good'), 1);
    sibling('a', _session('good'), 1);
    expect(await sessions.adoptSibling(_app), 'a');
  });

  test('no donor is an auth error, another error goes through', () async {
    await expectLater(
      sessions.connect(_app),
      throwsA(isA<FirebaseAuthError>()),
    );
    await expectLater(
      sessions.connect(
        _app,
        clientFor: (_) => throw const SocketException('x'),
      ),
      throwsA(isA<SocketException>()),
    );
  });

  test('a silent server is a ClientException', () async {
    const limit = Duration(milliseconds: 20);
    final url = Uri.parse('https://db.invalid');
    final never = TimedClient(
      MockClient((_) => Completer<http.Response>().future),
      limit,
    );
    await expectLater(never.get(url), throwsA(isA<http.ClientException>()));
    final body = StreamController<List<int>>();
    final stalls = TimedClient(
      MockClient.streaming(
        (_, _) async => http.StreamedResponse(body.stream, 200),
      ),
      limit,
    );
    await expectLater(stalls.get(url), throwsA(isA<http.ClientException>()));
    unawaited(body.close());
    final quick = TimedClient(_auth([]), limit)..close();
    expect(quick.timeout, limit);
  });
}
