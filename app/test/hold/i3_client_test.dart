import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/hold/i3_client.dart';

import 'fake_i3.dart';

void main() {
  I3Client answering(
    String out, {
    int code = 0,
    String err = '',
    List<List<String>>? asked,
  }) => I3Client(
    run: (_, args) async {
      asked?.add(args);
      return ProcessResult(0, code, out, err);
    },
  );

  test('hasMode reads the modes of the config', () async {
    expect(await answering('["default","exercise"]').hasMode('exercise'), true);
    expect(await answering('["default"]').hasMode('exercise'), false);
    expect(await answering('null').hasMode('exercise'), false);
  });

  test('commands go in one call, and none makes no call', () async {
    final asked = <List<String>>[];
    final client = answering('', code: 2, asked: asked);
    await client.command([]);
    await client.command(['mode "exercise"', 'focus parent']);
    expect(asked, [
      ['mode "exercise"; focus parent'],
    ]);
  });

  test('no answer, nonsense or no i3-msg is "unreachable"', () async {
    final missing = I3Client(
      run: (program, args) => throw ProcessException(program, args, 'gone'),
    );
    for (final (client, reason) in [
      (answering('', code: 1, err: 'no socket\n'), 'no socket'),
      (answering('{'), 'get_binding_modes'),
      (missing, 'gone'),
    ]) {
      await expectLater(
        client.hasMode('exercise'),
        throwsA(
          isA<I3Unreachable>().having((e) => '$e', 'text', contains(reason)),
        ),
      );
    }
  });

  test('one event per line, until closed', () async {
    final process = FakeProcess();
    final started = <String>[];
    final client = I3Client(
      start: (program, args) async {
        started.addAll([program, ...args]);
        return process;
      },
    )..close(); // nothing runs yet: no harm
    final seen = (await client.events()).take(4).toList();
    Map<String, Object> key(String symbol) => {
      'change': 'run',
      'binding': {
        'symbol': symbol,
        'event_state_mask': ['ctrl'], // i3's own spelling, measured
      },
    };
    process
      ..say(jsonEncode({'change': 'new'}))
      ..say(jsonEncode(key('w')))
      ..say(jsonEncode(key('t')))
      ..say(jsonEncode({'change': 'close'}));
    expect(await seen, [false, false, true, false]); // true: Ctrl+T
    expect(started, containsAll(['i3-msg', 'subscribe', '-m']));
    client.close();
    expect(process.killed, true);
  });
}
