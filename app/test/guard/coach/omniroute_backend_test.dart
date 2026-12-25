import 'dart:convert';

import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/omniroute_backend.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';
import 'model_server.dart';

void main() {
  final all = golden('coach_omniroute_backend').cast<Json>();
  Iterable<Json> rows(String kind) => all.where((row) => row['kind'] == kind);
  const second = Duration(seconds: 1);

  Matcher gatewayError(Object text) => throwsA(
    isA<ModelDown>()
        .having((e) => e.kind, 'kind', 'GatewayError')
        .having((e) => e.message, 'message', text),
  );

  test('the address and the key file follow the environment', () {
    for (final row in rows('base')) {
      expect(gatewayUrl((row['env']! as Json).cast()), row['out']);
    }
    expect(gatewayUrl({}), 'http://127.0.0.1:20128');
    expect(gatewayKeyFile({'HOME': '/h'}), '/h/.config/omniroute/api_key');
  });

  test('sends a prompt to this PC only', () async {
    final key = '${tempHome().home}/key';
    put(key, 'k');
    final server = await ModelServer.start(
      (request, body) async => (200, '{}'),
    );
    for (final row in rows('url')) {
      final url = row['url']! as String;
      server.seen.clear();
      final asked = server.standIn(
        () => gatewayJson(url, {}, second, keyFile: key),
      );
      if (row['sent'] == true) {
        expect(await asked, isEmpty, reason: url);
      } else {
        await expectLater(
          asked,
          throwsA(
            isA<FormatException>().having((e) => e.message, 'why', row['text']),
          ),
        );
      }
      expect(server.seen, hasLength(row['sent'] == true ? 1 : 0), reason: url);
    }
  });

  test('refuses an address before it reads the key', () async {
    await expectLater(
      gatewayJson('http://evil.com/', {}, second, keyFile: '/nope'),
      throwsFormatException,
    );
    await expectLater(
      gatewayJson('http://localhost:1/', {}, second, keyFile: '/nope'),
      gatewayError(
        "OmniRoute key unreadable: [Errno 2] No such file or directory: '/nope'",
      ),
    );
  });

  test('reads the key as Python does', () {
    final home = tempHome().home;
    for (final row in rows('key')) {
      final name = row['name']! as String;
      final path = name == '.' ? home : '$home/$name';
      if (row['text'] case final String text) put(path, text);
      Json got;
      try {
        got = {'ok': readGatewayKey(path)};
      } on ModelDown catch (error) {
        got = {
          'error': error.kind,
          'text': error.message.replaceAll(home, '<tmp>'),
        };
      }
      expect(got, row['got'], reason: name);
    }
  });

  test('a key no header can hold is refused and not shown', () {
    final path = '${tempHome().home}/key';
    for (final text in ['sek\nrit', 'sekrit\u017c']) {
      put(path, text);
      expect(() => readGatewayKey(path), gatewayError(isNot(contains('sek'))));
    }
  });

  test('asks the gateway as Python does', () async {
    for (final row in rows('chat')) {
      await expectChat(askGateway, row);
    }
  });

  test('sends the key and the question over HTTP', () async {
    final key = '${tempHome().home}/key';
    put(key, 'sekrit\n');
    final server = await ModelServer.start((request, body) async {
      return (200, '{"choices": [{"message": {"content": "Hint"}}]}');
    });
    final reply = await askGateway(
      [
        {'role': 'user', 'content': 'q'},
      ],
      environment: {
        gatewayUrlVariable: server.url.replaceAll(RegExp(r'/$'), ''),
      },
      post: (url, payload, timeout) =>
          gatewayJson(url, payload, timeout, keyFile: key),
    );
    expect(reply.text, 'Hint');
    final seen = server.seen.single;
    expect((seen.method, seen.path), ('POST', '/v1/chat/completions'));
    expect(seen.headers['authorization'], 'Bearer sekrit');
    expect(jsonDecode(seen.body), containsPair('model', 'free-best'));
  });
}
