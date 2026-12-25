import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/login.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  late HttpServer server;
  var code = 200;
  var body = '';
  String? sent;

  setUp(() async {
    code = 200;
    final bound = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server = bound;
    bound.listen((request) async {
      sent = request.headers.value(HttpHeaders.cookieHeader);
      await utf8.decodeStream(request);
      final response = request.response
        ..statusCode = code
        ..write(body);
      await response.close();
    });
    addTearDown(() => bound.close(force: true));
  });

  Uri address() => Uri.parse('http://127.0.0.1:${server.port}/graphql/');

  test('a sign-in prints and writes what Python does', () async {
    catchLog();
    for (final row in golden('pool_login').cast<Map<String, dynamic>>()) {
      final path = '${tempHome().home}/sub/cookies.json';
      code = row['code'] as int;
      body = row['body'] as String;
      final typed = (row['typed'] as List).cast<String>().iterator;
      final printed = StringBuffer();
      final saved = await login(
        path,
        address: address(),
        reader: () => typed.moveNext() ? typed.current : null,
        write: printed.write,
      );
      expect(saved, row['saved'], reason: '$row');
      expect('$printed'.replaceAll(path, 'PATH'), row['printed']);
      final file = File(path);
      expect(file.existsSync() ? file.readAsStringSync() : null, row['file']);
      if (row['mode'] case final int mode) {
        expect(file.statSync().mode & 0x1ff, mode);
      }
    }
    expect(sent, contains('LEETCODE_SESSION=s'));
  });

  test('a file that cannot be written is said so', () async {
    final log = catchLog();
    final home = tempHome().home;
    put('$home/blocked', 'a file, not a folder');
    body = '{"data":{"question":{"status":"ac"}}}';
    final printed = StringBuffer();
    final saved = await login(
      '$home/blocked/cookies.json',
      address: address(),
      reader: () => 'x',
      write: printed.write,
    );
    expect(saved, isFalse);
    expect('$printed', contains('verified, but could not write $home/blocked'));
    expect(log.single, startsWith('could not write cookies to'));
  });

  test('an unreachable LeetCode refuses the cookies', () async {
    final (ok, reason) = await verifyCookies(
      (query, variables) async => const Answer(transportError: 'no route'),
    );
    expect(ok, isFalse);
    expect(reason, 'could not reach LeetCode: no route');
  });

  test('without a writer the prompts go to standard output', () async {
    expect(await login('/nowhere', reader: () => null), isFalse);
  });
}
