import 'dart:io';

import 'package:leetcode_guard/guard/attempt_server.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'wire.dart';

/// 2026-12-24 12:00 UTC, as in the golden script.
final _noon = DateTime.utc(2026, 12, 24, 12);

const _pool =
    '{"version": 1, "fetched_at": 1, "problems": '
    '[{"titleSlug": "two-sum", "difficulty": "Easy", "acRate": 1}]}';

const _beat = '{"slug": "two-sum", "tab": "editorial"}';

String _post(String body, {String? length}) =>
    'POST /beat HTTP/1.1\r\n'
    'Content-Length: ${length ?? body.length}\r\n\r\n$body';

Future<AttemptServer> _serving({String? pool = _pool}) async {
  final files = tempHome();
  if (pool != null) put(files.pool, pool);
  final server = AttemptServer(
    files,
    port: 0,
    clock: () => _noon,
    stall: const Duration(milliseconds: 200),
  );
  expect(await server.start(), isTrue);
  addTearDown(server.stop);
  return server;
}

void main() {
  test('answers and writes what Python does', () async {
    for (final run in golden('histc_beat').cast<Map<String, Object?>>()) {
      catchLog();
      final server = await _serving(pool: run['pool'] as String?);
      final store = File(server.files.data('attempts.json'));
      for (final row in (run['asked']! as List).cast<Map<String, Object?>>()) {
        final request = row['request']! as String;
        final reply = await ask(server.port!, request);
        expect(reply?.$1, row['status'], reason: request);
        expect(reply?.$2, row['headers'], reason: request);
        expect(
          store.existsSync() ? store.readAsStringSync() : null,
          row['after'],
          reason: request,
        );
      }
    }
  });

  test('drops a length that is no number without writing', () async {
    final server = await _serving();
    for (final length in ['x', '-1', '+2', '']) {
      expect(await ask(server.port!, _post('', length: length)), isNull);
    }
    expect(File(server.files.data('attempts.json')).existsSync(), isFalse);
  });

  test('drops a body that stalls and refuses one cut short', () async {
    final log = catchLog();
    final server = await _serving();
    final short = _post('ab', length: '5');
    expect(await ask(server.port!, short), isNull);
    final cut = short.replaceFirst('HTTP/1.1', 'HTTP/1.0');
    expect((await ask(server.port!, cut, close: true))?.$1, 400);
    expect(log, [contains('did not arrive'), contains('cut short')]);
  });

  test('says unavailable when the store cannot be written', () async {
    catchLog();
    final server = await _serving();
    final held = FileLock.tryTake(
      '${server.files.data('attempts.json')}.lock',
    )!;
    addTearDown(held.release);
    expect((await ask(server.port!, _post(_beat)))?.$1, 503);
  });

  test('a taken port is logged and survived', () async {
    final log = catchLog();
    final first = await _serving();
    final second = AttemptServer(first.files, port: first.port!);
    expect(await second.start(), isFalse);
    expect(second.up, isFalse);
    expect(second.port, isNull);
    expect(log.single, contains('cannot listen for attempt heartbeats'));
    await second.stop();
    expect(first.up, isTrue);
    await first.stop();
    await first.stop();
    expect(first.up, isFalse);
  });
}
