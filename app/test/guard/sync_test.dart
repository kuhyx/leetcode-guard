import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:leetcode_guard/guard/e2e.dart';
import 'package:leetcode_guard/guard/sync.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'memory_store.dart';

const _device = '11111111-1111-4111-8111-111111111111';
const _cheap = Argon2Params(memoryKiB: 8, iterations: 1, parallelism: 1);

LedgerSync _sync([Future<http.Response> Function(http.Request)? answer]) {
  final files = tempHome();
  return LedgerSync(
    files,
    MockClient(answer ?? (_) async => fail('no network expected')),
    e2e: E2e(files, params: _cheap),
  );
}

void main() {
  final rows = golden('syncb_sync').cast<Map<String, dynamic>>();
  final layout = E2eLayout.of(syncPathPrefix);

  test('whole syncs do what Python does', () async {
    catchLog();
    final sync = _sync();
    final files = sync.files;
    final state = File(files.data('sync_state-e2e.json'));
    put(files.data('.device_id'), ' $_device\n');
    put(sync.e2e.passwordPath, 'made up passphrase\n');
    final ledger = '${files.home}/ledger.json';
    final keyHex = rows.first['key'] as String;
    final key = await E2eKey.fromBytes([
      for (var at = 0; at < 64; at += 2)
        int.parse(keyHex.substring(at, at + 2), radix: 16),
    ]);
    for (final (number, row) in rows.indexed) {
      final reason = 'run $number';
      final store = MemoryStore((row['files'] as Map).cast<String, String>());
      if (row['dead'] == true) store.failure = RemoteSyncError('refused');
      // Python's last run has no passphrase and no cached key.
      if (number == rows.length - 1) {
        Directory(sync.e2e.stateDir).deleteSync(recursive: true);
        put(sync.e2e.passwordPath, '');
      }
      put(ledger, row['ledger'] as String);
      final result = await sync.syncQuietly(
        ledger,
        row['hmac'] == true ? goldenKey : null,
        remote: store,
      );
      expect(
        [result.pushed, result.recordCount, result.mergedIn],
        row['result'],
        reason: reason,
      );
      expect(result.reason, row['reason'], reason: reason);
      expect(File(ledger).readAsStringSync(), row['saved'], reason: reason);
      expect(
        state.existsSync() ? state.readAsStringSync() : null,
        row['state_after'],
        reason: reason,
      );
      store.failure = null;
      expect(
        await store.getStringMap(layout.revsPath),
        row['revs'],
        reason: reason,
      );
      final view = sealed(store, key, layout);
      const ours = 'leetcode-guard-sync/devices-e2e/$_device/ledger.json';
      final theirs = (row['plain'] as Map)[ours];
      if (theirs != null) {
        expect(await view.getFileText(ours), theirs, reason: reason);
      }
    }
  });

  test('without config or token the network is left alone', () async {
    catchLog();
    final sync = _sync();
    final result = await sync.sync('${sync.files.home}/l.json', goldenKey);
    expect(result.reason, contains('sync is disabled'));
  });

  test('a token alone is the GitHub mirror', () async {
    catchLog();
    final sync = _sync();
    put(sync.files.config('sync_token'), 'made-up-token\n');
    expect(await sync.ownStore(), isA<GitHubClient>());
  });

  test('the shared config is Firebase, and its failure is told', () async {
    catchLog();
    final sync = _sync();
    final config = '${sync.files.home}/.config/crdt-sync/firebase.json';
    put(config, '[]');
    final ledger = '${sync.files.home}/l.json';
    final refused = await sync.sync(ledger, goldenKey);
    expect(refused.reason, startsWith('sync failed: no sibling app under'));
    put('${sync.files.home}/.config/$syncAppName/firebase_auth.json', {
      'id_token': 'i',
      'refresh_token': 'r',
      'expires_at': '2030-01-01T00:00:00+00:00',
    });
    final unusable = await sync.sync(ledger, goldenKey);
    expect(unusable.reason, startsWith('sync failed: no sibling app under'));
    put(config, {
      'apiKey': 'made-up',
      'databaseUrl': 'https://db.invalid',
      'projectId': 'p',
      'uid': 'u',
      'email': 'a@b.invalid',
    });
    expect(await sync.ownStore(), isA<FirebaseRestClient>());
  });

  test('a bad setting met while syncing is a failure', () async {
    catchLog();
    final sync = _sync();
    put(sync.e2e.passwordPath, 'made up passphrase');
    final store = MemoryStore()..failure = ConfigException('unusable');
    final result = await sync.sync(
      '${sync.files.home}/l.json',
      goldenKey,
      remote: store,
    );
    expect(result.reason, 'sync failed: unusable');
  });

  test('the sealing defaults to the same home', () {
    final files = tempHome();
    final sync = LedgerSync(files, MockClient((_) async => fail('no network')));
    expect(sync.e2e.files, files);
  });

  test('the state file is forgiving', () async {
    final path = '${tempHome().home}/s/state.json';
    final state = FileSyncState(path);
    expect((await state.load()).peerRevs, isEmpty);
    for (final text in ['nope', '[]', '{"pushed_rev": 1, "peer_revs": 2}']) {
      put(path, text);
      final read = await state.load();
      expect(read.pushedRev, isNull);
      expect(read.peerRevs, isEmpty);
    }
    put(
      path,
      jsonEncode({
        'pushed_rev': 'a',
        'peer_revs': {'x': 'y', 'z': 1},
      }),
    );
    expect((await state.load()).peerRevs, {'x': 'y'});
    await state.save(const SyncState(pushedRev: 'b'));
    expect(
      File(path).readAsStringSync(),
      '{"pushed_rev": "b", "peer_revs": {}}',
    );
  });

  test('a device id is made once', () {
    final path = '${tempHome().home}/d/.device_id';
    final id = deviceIdentity(path);
    expect(id, matches(RegExp('^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab]')));
    expect(File(path).readAsStringSync(), '$id\n');
    expect(deviceIdentity(path), id);
  });
}
