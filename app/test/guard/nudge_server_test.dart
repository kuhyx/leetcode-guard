import 'package:leetcode_guard/guard/nudge_server.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'wire.dart';

void main() {
  test('answers and rings as Python does', () async {
    var rings = 0;
    final server = NudgeServer(() => rings++, port: 0);
    expect(await server.start(), isTrue);
    addTearDown(server.stop);
    for (final row in golden('histc_nudge').cast<Map<String, Object?>>()) {
      final request = row['request']! as String;
      final reply = await ask(server.port!, request);
      expect(reply?.$1, row['status'], reason: request);
      expect(reply?.$2, row['headers'], reason: request);
      expect(rings, row['rings'], reason: request);
    }
  });

  test('a failing ring drops the request, not the server', () async {
    final log = catchLog();
    final server = NudgeServer(() => throw StateError('boom'), port: 0);
    await server.start();
    addTearDown(server.stop);
    const ring = 'POST /nudge HTTP/1.1\r\n\r\n';
    expect(await ask(server.port!, ring), isNull);
    expect(await ask(server.port!, ring), isNull);
    expect(log, hasLength(2));
    final second = NudgeServer(() {}, port: server.port!);
    expect(await second.start(), isFalse);
    expect(second.port, isNull);
  });
}
