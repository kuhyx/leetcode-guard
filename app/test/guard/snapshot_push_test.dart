import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:leetcode_guard/guard/coach_view.dart';
import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/e2e.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/postmortem_progress.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/snapshot_files.dart';
import 'package:leetcode_guard/guard/snapshot_push.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'status2_home.dart';

/// Records every write; the [at]-th one throws [error].
class _Store implements RemoteStore {
  new([this.error, this.at = 0]);

  final Exception? error;
  final int at;
  final calls = <List<String>>[];

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async {
    if (error case final failure? when calls.length == at) throw failure;
    calls.add([path, text, message]);
  }

  @override
  Future<List<String>> listDirectory(String path) async => [];

  @override
  Future<String?> getFileText(String path) async => null;

  @override
  Future<void> deleteFile(String path, {String message = ''}) async {}

  @override
  Future<bool> canAccessRemote() async => true;

  @override
  void close() {}
}

Exception _error(String kind) {
  final message = 'made up $kind failure';
  return switch (kind) {
    'sync' => RemoteSyncError(message),
    'config' => ConfigException(message),
    'locked' => GuardE2eLockedError(message),
    _ => FormatException(message),
  };
}

final _coach = Coach(
  loadClusters: () => {},
  clusterProgress: (_) => {},
  dueRetests: (_) => [],
  retestCommand: (slug) => slug,
  howTo: (_) => {},
);

Asker _offline() => (
  post: (query, variables) async => const Answer(transportError: 'no'),
  signIn: const SignIn('signed out'),
  username: 'nobody',
);

String? _read(String path) =>
    File(path).existsSync() ? File(path).readAsStringSync() : null;

void main() {
  test('pushes, records and words them as Python does', () async {
    catchLog();
    final files = tempHome();
    final rows = golden('status2_push').cast<Map<String, dynamic>>();
    for (final (number, row) in rows.indexed) {
      final kind = row['kind'] as String?;
      final at = row['at'] as int;
      final store = _Store(kind == null || at < 0 ? null : _error(kind), at);
      final result = await pushQuietly(
        files,
        gather: () async =>
            jsonDecode(row['snapshot'] as String) as Map<String, dynamic>,
        connect: () async =>
            kind != null && at < 0 ? throw _error(kind) : store,
      );
      final [pushed, reason, size] = row['result'] as List;
      final why = 'row $number';
      expect(
        [result.pushed, result.reason, result.size],
        [pushed, reason, size],
        reason: why,
      );
      expect(store.calls, row['calls'], reason: why);
      expect(_read(localSnapshotFile(files)), row['local'], reason: why);
      expect(_read(pushStateFile(files)), row['state'], reason: why);
    }
  });

  test('the command prints the reason and exits by the outcome', () async {
    catchLog();
    for (final (store, expected) in [(_Store(), 0), (null, 1)]) {
      final said = <String>[];
      final code = await cmdPushSnapshot(
        tempHome(),
        gather: () async => {'generated_at': 'now'},
        connect: () async => store ?? (throw _error('sync')),
        out: said.add,
      );
      expect(code, expected);
      expect(said.single, contains(expected == 0 ? 'pushed' : 'failed'));
    }
  });

  test('a network failure of the system is a failed push', () async {
    catchLog();
    final result = await pushSnapshot(tempHome(), {
      'generated_at': 'now',
    }, connect: () async => throw const SocketException('down'));
    expect(result.pushed, isFalse);
    expect(result.reason, startsWith('snapshot push failed: SocketException'));
  });

  test('a home is gathered in the order Python writes it', () async {
    catchLog();
    for (final row in golden('status2_gather').cast<Map<String, dynamic>>()) {
      final home = homeOf(row);
      final snapshot = await gatherSnapshot(
        home,
        paths: pathsOf(home),
        key: null,
        coach: _coach,
        now: momentOf(row),
        open: _offline,
        systemctl: (_) async => null,
        which: (_) => null,
        environment: const {},
      );
      // Python's golden was made without the coach package.
      snapshot['coach'] = null;
      // The lock's screen is newer than the Python golden.
      ((snapshot['status']! as Map)['lock'] as Map).remove('view');
      final python = jsonDecode(row['text'] as String) as Map<String, dynamic>;
      expect(snapshot.keys.toList(), python.keys.toList());
      expect(
        plainJson(snapshot)
            .replaceAll(home.home, '<home>')
            .replaceAll(RegExp('"generated_at": "[^"]+"'), ''),
        plainJson(python).replaceAll(RegExp('"generated_at": "[^"]+"'), ''),
      );
    }
  });

  test('a post-mortem time beyond any float is written as Infinity', () {
    for (final row in golden('status2_infinite').cast<Map<String, dynamic>>()) {
      final tutor = tempHome().tutor;
      put('$tutor/postmortems/progress.json', row['text'] as String);
      expect(plainJson(readProgress(tutor)), row['written']);
    }
  });

  test('an unreadable post-mortem progress is unknown', () async {
    catchLog();
    final home = tempHome();
    // A folder where the file belongs cannot be read.
    Directory('${home.tutor}/postmortems/progress.json')
        .createSync(recursive: true);
    final snapshot = await gatherSnapshot(
      home,
      paths: pathsOf(home),
      key: null,
      coach: _coach,
      now: goldenNow,
      open: _offline,
      systemctl: (_) async => null,
      which: (_) => null,
      environment: const {},
    );
    expect(snapshot['postmortem_progress'], isNull);
  });

  test('the store is signed in, unlocked and sealed', () async {
    catchLog();
    final files = tempHome();
    final config = '${files.home}/.config';
    final written = <String, String>{};
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      written[request.uri.path] = await utf8.decodeStream(request);
      await request.response.close();
    });
    put('$config/crdt-sync/firebase.json', {
      'apiKey': 'made-up',
      'databaseUrl': 'http://127.0.0.1:${server.port}',
      'projectId': 'p',
      'uid': 'u',
      'email': 'a@b.invalid',
    });
    put('$config/$snapshotApp/firebase_auth.json', {
      'id_token': 'i',
      'refresh_token': 'r',
      'expires_at': '2099-01-01T00:00:00+00:00',
    });
    put('$config/crdt-sync/password', 'made up passphrase\n');
    final database = <String, String>{};
    final network = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'PUT') database[path] = request.body;
      return http.Response(database[path] ?? 'null', 200);
    });
    final store = await openSnapshotStore(
      files,
      network,
      e2e: E2e(
        files,
        params: const Argon2Params(memoryKiB: 8, iterations: 1, parallelism: 1),
      ),
    );
    await store.putFileText(heartbeatPath, 'beat', message: 'm');
    expect(written.keys, ['/$heartbeatPath.json']);
    expect(written.values.single, isNot(contains('beat')));
  });

  group('standsBy', () {
    late Directory home;
    setUp(() => home = Directory.systemTemp.createTempSync('standby'));
    tearDown(() => home.deleteSync(recursive: true));

    void role(String text) => File('${home.path}/.config/failover/role')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    Future<bool> asked(String? tutor) =>
        standsBy(GuardFiles(home.path), (_) async => tutor);

    test('a PC with no role, or the main one, publishes', () async {
      expect(await asked('inactive\n'), isFalse);
      role('main\n');
      expect(await asked('inactive\n'), isFalse);
    });

    test('the standby publishes only while it runs the tutor', () async {
      role('standby\n');
      expect(await asked('inactive\n'), isTrue);
      expect(await asked(null), isTrue);
      expect(await asked('active\n'), isFalse);
    });

    test('a standby keeps its local copy and never connects', () async {
      role('standby');
      final files = GuardFiles(home.path);
      final result = await pushSnapshot(
        files,
        {'generated_at': 'now'},
        connect: () async => throw StateError('connected'),
        systemctl: (_) async => 'inactive',
      );
      expect(result.reason, 'standby PC: not published');
      expect(File(localSnapshotFile(files)).existsSync(), isTrue);
    });
  });
}
