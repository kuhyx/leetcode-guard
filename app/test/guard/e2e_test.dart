import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:leetcode_guard/guard/e2e.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'memory_store.dart';

const _old = 'leetcode-guard-sync/devices';
const _cheap = Argon2Params(memoryKiB: 8, iterations: 1, parallelism: 1);

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Future<Map<String, String?>> _plain(MemoryStore store, E2eKey key) async {
  final layout = E2eLayout.of(_old);
  final view = sealed(store, key, layout);
  return {
    for (final path in store.files.keys)
      if (path.startsWith('${layout.prefix}/'))
        path: await view.getFileText(path),
  };
}

void main() {
  final rows = golden('syncb_e2e').cast<Map<String, dynamic>>();
  final layout = E2eLayout.of(_old);

  E2e setUpHome(Map<String, dynamic> row) {
    final e2e = E2e(tempHome(), params: _cheap);
    put(e2e.passwordPath, row['passphrase'] as String);
    if (row['cached'] case final String cached) {
      // sha256 of the old prefix, as the Python names the file.
      put('${e2e.stateDir}/e2e-$_slug.key', cached);
    }
    return e2e;
  }

  test('a store is opened, copied or locked as by Python', () async {
    catchLog();
    for (final row in rows.where((row) => row.containsKey('before'))) {
      final before = (row['before'] as Map).cast<String, String>();
      final e2e = setUpHome(row);
      final store = MemoryStore(before);
      final reason = '${row['passphrase']} ${row['cached']} $before';
      if (row['error'] case final String error) {
        await expectLater(
          e2e.open(store, _old),
          throwsA(
            error == 'locked'
                ? isA<GuardE2eLockedError>()
                : isA<E2eHeaderError>(),
          ),
          reason: reason,
        );
        expect(store.files, before, reason: reason);
        continue;
      }
      final opened = await e2e.open(store, _old);
      final key = '${e2e.stateDir}/e2e-$_slug.key';
      expect(
        File('${e2e.stateDir}/e2e-$_slug.copied').readAsStringSync(),
        row['memo'],
        reason: reason,
      );
      if (row['cached'] == null) {
        expect(File(key).statSync().mode & 511, 384, reason: reason);
      }
      expect(
        await _plain(store, opened.key),
        hasLength((row['plain'] as Map).length),
      );
      if (before.containsKey(layout.e2ePath)) {
        expect(File(key).readAsStringSync(), row['key'], reason: reason);
        expect(
          _hex(opened.key.bytes),
          (row['key'] as String).trim().toLowerCase(),
          reason: reason,
        );
        final ours = await _plain(store, opened.key);
        final theirs = (row['plain'] as Map).cast<String, String>();
        expect(ours.keys, theirs.keys);
        for (final path in ours.keys) {
          expect(jsonDecode(ours[path]!), jsonDecode(theirs[path]!));
        }
      }
    }
  });

  test('what Python sealed is opened here', () async {
    final row = rows.first;
    final store = MemoryStore((row['after'] as Map).cast<String, String>());
    final e2e = setUpHome(row);
    final opened = await e2e.open(store, _old);
    expect(_hex(opened.key.bytes), row['key']);
    expect(await _plain(store, opened.key), row['plain']);
  });

  test('the Dart sample Python opened is still ours', () async {
    final row = rows.singleWhere((row) => row.containsKey('dart'));
    final store = MemoryStore((row['dart'] as Map).cast<String, String>());
    final key = await unlockE2e(
      store: store,
      pathPrefix: layout.prefix,
      passphrase: 'made up passphrase',
      e2ePath: layout.e2ePath,
    );
    expect(await _plain(store, key), row['plain']);
    expect((row['plain'] as Map).values.single, '{"sealed by": "Dart ż"}');
  });

  test('the passphrase file is read as Python reads it', () {
    catchLog();
    final e2e = E2e(tempHome());
    for (final row in rows.where((row) => row.containsKey('read'))) {
      if (row['file'] case final String file) {
        File(e2e.passwordPath)
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(base64Decode(file));
      }
      expect(e2e.readPassphrase(), row['read']);
    }
  });

  test('the shared header is made once and opens both trees', () async {
    final e2e = E2e(tempHome(), params: _cheap);
    put(e2e.passwordPath, 'made up passphrase\n');
    final store = MemoryStore();
    final key = await e2e.unlockShared(store);
    expect(store.files.keys.single, snapshotLayout.e2ePath);
    expect(appErrorsLayout.e2ePath, snapshotLayout.e2ePath);
    expect((await e2e.unlockShared(store)).bytes, key.bytes);
  });

  _extra();
}

void _extra() {
  test(
    'an unreadable cached key is derived again, and locked says why',
    () async {
      catchLog();
      final e2e = E2e(tempHome(), params: _cheap);
      File('${e2e.stateDir}/e2e-$_slug.key')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([0xff, 0xfe]);
      await expectLater(
        e2e.open(MemoryStore(), _old),
        throwsA(
          isA<GuardE2eLockedError>().having(
            (error) => '$error',
            'message',
            'no crdt-sync passphrase on this device',
          ),
        ),
      );
    },
  );
}

const _slug = '58a47b8479b779e8';
