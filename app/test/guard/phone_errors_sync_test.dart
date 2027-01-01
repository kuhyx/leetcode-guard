import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:leetcode_guard/guard/e2e.dart';
import 'package:leetcode_guard/guard/phone_errors.dart';
import 'package:leetcode_guard/guard/phone_errors_sync.dart';
import 'package:leetcode_guard/guard/snapshot_push.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

/// A `notify-send` that runs [body] in a shell.
String _program(String body) {
  final path = '${tempHome().home}/notify-send';
  put(path, '#!/bin/sh\n$body\n');
  Process.runSync('chmod', ['755', path]);
  return path;
}

void main() {
  test('mirrors and announces what Python does', () async {
    catchLog();
    final home = tempHome().home;
    final path = '$home/share/phone_errors.json';
    Directory('$home/blocked').createSync();
    final rows = golden('status2_phone').cast<Map<String, dynamic>>();
    for (final (number, row) in rows.indexed) {
      final told = <List<String>>[];
      final line = await syncPhoneErrors(
        row['unwritable'] as bool ? '$home/blocked' : path,
        () async => jsonDecode(row['raw'] as String),
        notify: (title, body) async {
          told.add([title, body]);
          return told.length.isEven;
        },
      );
      final why = 'row $number';
      expect(line, row['line'], reason: why);
      expect(told, row['told'], reason: why);
      final mirror = File(path);
      expect(
        mirror.existsSync() ? mirror.readAsStringSync() : null,
        row['mirror'],
        reason: why,
      );
    }
  });

  test('a failure to fetch is a line naming its type only', () async {
    final log = catchLog();
    final path = '${tempHome().home}/mirror.json';
    for (final error in <Exception>[
      ConfigException('?auth=x'),
      RemoteSyncError('?auth=x'),
      const GuardE2eLockedError('?auth=x'),
      const SocketException('?auth=x'),
      const FormatException('?auth=x'),
    ]) {
      final line = await syncPhoneErrorsQuietly(path, () async => throw error);
      expect(line, 'unavailable (${error.runtimeType})');
    }
    expect(log, hasLength(5));
    expect(log.join(), isNot(contains('auth')));
    expect(
      await syncPhoneErrorsQuietly(path, () async => null),
      '0 kept, 0 new',
    );
    expect(File(path).existsSync(), isTrue);
  });

  test('notify-send gets the name, the title and the body', () async {
    final log = catchLog();
    final said = '${tempHome().home}/said';
    final program = _program('printf "%s|" "\$@" > $said; echo out');
    expect(
      await sendNotification(phoneErrorTitle, 'a b', which: (_) => program),
      isTrue,
    );
    expect(
      File(said).readAsStringSync(),
      '--app-name=leetcode-guard|LeetGuard  ⚠|a b|',
    );
    expect(log, isEmpty);
  });

  test('a notification that fails is told and logged', () async {
    final log = catchLog();
    final cases = [
      (null, 'notify-send not found; no desktop notification: body'),
      (
        _program('echo " no bus " >&2; exit 3'),
        'notify-send exited 3 (no bus); no desktop notification: body',
      ),
      (
        _program('exit 1'),
        'notify-send exited 1 (no stderr; is a DBus session reachable?); '
            'no desktop notification: body',
      ),
    ];
    for (final (program, line) in cases) {
      expect(
        await sendNotification('t', 'body', which: (_) => program),
        isFalse,
      );
      expect(log.removeLast(), line);
    }
    for (final program in ['/nowhere/notify-send', _program('sleep 5')]) {
      expect(
        await sendNotification(
          't',
          'body',
          which: (_) => program,
          timeout: const Duration(milliseconds: 200),
        ),
        isFalse,
      );
      expect(log.removeLast(), startsWith('desktop notification failed ('));
    }
  });

  test('the errors are read signed in and opened', () async {
    catchLog();
    final files = tempHome();
    final config = '${files.home}/.config';
    put('$config/crdt-sync/firebase.json', {
      'apiKey': 'made-up',
      'databaseUrl': 'http://127.0.0.1:1',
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
    final asked = <String>[];
    final network = MockClient((request) async {
      final path = request.url.path;
      asked.add(path);
      if (request.method == 'PUT') database[path] = request.body;
      return http.Response(database[path] ?? 'null', 200);
    });
    final errors = await fetchPhoneErrors(
      files,
      network,
      e2e: E2e(
        files,
        params: const Argon2Params(memoryKiB: 8, iterations: 1, parallelism: 1),
      ),
    );
    expect(errors, isEmpty);
    expect(asked.last, contains('app_errors'));
    expect(phoneErrorsFile(files), endsWith('phone_errors.json'));
  });
}
