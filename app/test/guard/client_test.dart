import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

/// A server on this PC that takes the place of LeetCode.
Future<Uri> serve(FutureOr<void> Function(HttpRequest) answer) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen(answer);
  return Uri.http('127.0.0.1:${server.port}', '/graphql/');
}

/// A client of [address] that is closed after the test.
LeetCodeClient clientOf(
  Uri address, {
  Cookies? cookies,
  Duration timeout = const Duration(seconds: 15),
}) {
  final client = LeetCodeClient(
    cookies: cookies,
    address: address,
    timeout: timeout,
    throttle: Throttle(Duration.zero),
  );
  addTearDown(client.close);
  return client;
}

void main() {
  test('reads the cookie file as Python does', () {
    catchLog();
    for (final row in golden('client_cookies').cast<Json>()) {
      if (row['rejected'] case final String note) {
        expect(SignIn.rejected.note, note);
        expect(SignIn.rejected.cookies, isNull);
        continue;
      }
      final path = '${tempHome().home}/cookies.json';
      if (row['file'] case final String text) put(path, text);
      final read = SignIn.load(path);
      final pair = switch (read.cookies) {
        null => null,
        (:final session, :final csrf) => [session, csrf],
      };
      expect(pair, row['cookies'], reason: '${row['file']}');
      expect(read.note.replaceAll(path, 'PATH'), row['note']);
    }
  });

  test('asks the questions Python asks', () {
    final asked = [
      (poolQuery, poolVariables(skip: 100, limit: 50)),
      (recentAcQuery, recentAcVariables('kuhy')),
      (statementQuery, slugVariables('two-sum')),
      (statusQuery, slugVariables('two-sum')),
      (progressQuery, progressVariables('kuhy')),
      (identityQuery, const <String, Object?>{}),
      (solvedCountsHead, const <String, Object?>{}),
    ];
    expect([
      for (final (query, variables) in asked)
        {'query': query, 'variables': variables},
    ], golden('client_questions'));
  });

  test('sorts the answers as Python does', () async {
    catchLog();
    for (final row in golden('client_answers').cast<Json>()) {
      final reason = '${row['status']} ${row['body']}';
      final read = Answer.read(row['status']! as int, row['body']! as String);
      expect(read.data, row['data'], reason: reason);
      expect(read.errors, row['errors'], reason: reason);
      expect(read.transportError, row['transport'], reason: reason);
      expect(read.ok, row['ok'], reason: reason);
      final genuine = await looksLikeLeetCode((_, _) async => read);
      expect(genuine, row['genuine'], reason: reason);
    }
  });

  test('an error without a message is shown as it came', () {
    catchLog();
    final read = Answer.read(200, '{"errors": [{"code": 1}, null]}');
    expect(read.errors, ['{"code":1}', 'null']);
  });

  test('finds the question in an answer', () {
    expect(
      questionOf({
        'question': <String, Object?>{'status': 'ac'},
      }),
      {'status': 'ac'},
    );
    expect(questionOf({'question': null}), isNull);
    expect(questionOf(null), isNull);
  });

  test('sends its cookies, and those it is given on the way', () async {
    final seen = <HttpHeaders>[];
    final bodies = <String>[];
    final address = await serve((request) async {
      seen.add(request.headers);
      bodies.add(await utf8.decodeStream(request));
      request.response
        ..headers.add('set-cookie', '_cfuvid=a b"c; Path=/; Secure')
        ..headers.add('set-cookie', 'csrftoken=new; Path=/')
        ..headers.add('set-cookie', 'broken')
        ..write('{"data": {"name": "\u0142"}}');
      await request.response.close();
    });
    final client = clientOf(address, cookies: (session: 's', csrf: 'c'));
    final first = await client.post('query q', {'a': '\u0142'});
    await client.post('query q', const {});

    expect(first.data, {'name': '\u0142'});
    expect(jsonDecode(bodies.first), {
      'query': 'query q',
      'variables': {'a': '\u0142'},
    });
    expect(seen.map((headers) => headers.value('cookie')), [
      'LEETCODE_SESSION=s; csrftoken=c',
      'LEETCODE_SESSION=s; csrftoken=new; _cfuvid=a b"c',
    ]);
    expect(seen.last.value('x-csrftoken'), 'c');
    expect(seen.last.value('referer'), 'https://leetcode.com/problemset/all/');
    expect(seen.last.value('user-agent'), contains('leetcode-guard/1.0'));
    expect(seen.last.contentType?.mimeType, 'application/json');
  });

  test('a signed-out client sends no cookies', () async {
    final seen = <HttpHeaders>[];
    final address = await serve((request) async {
      seen.add(request.headers);
      await request.response.close();
    });
    catchLog();
    final read = await clientOf(address).post('q', const {});
    expect(read.transportError, 'LeetCode returned non-JSON');
    expect(seen.single.value('cookie'), isNull);
    expect(seen.single.value('x-csrftoken'), isNull);
  });

  test('no answer is an answer too', () async {
    final log = catchLog();
    final silent = await serve((_) {});
    final late = await clientOf(
      silent,
      timeout: const Duration(milliseconds: 50),
    ).post('q', const {});
    expect(late.transportError, startsWith('network error: Timeout'));

    final gone = await clientOf(Uri.http('127.0.0.1:1')).post('q', const {});
    expect(gone.transportError, startsWith('network error: Socket'));
    expect(gone.ok, isFalse);
    expect(log, hasLength(2));
    expect(await looksLikeLeetCode((_, _) async => gone), isFalse);
  });

  test('goes to LeetCode when told nothing else', () {
    final client = LeetCodeClient();
    addTearDown(client.close);
    expect('${client.address}', 'https://leetcode.com/graphql/');
  });

  test('keeps its distance between questions', () async {
    var now = Duration.zero;
    final slept = <Duration>[];
    final throttle = Throttle(
      const Duration(milliseconds: 500),
      now: () => now,
      sleep: (time) async {
        slept.add(time);
        now += time;
      },
    );
    expect(await throttle.wait(), Duration.zero);
    now += const Duration(milliseconds: 200);
    expect(await throttle.wait(), const Duration(milliseconds: 300));
    now += const Duration(seconds: 2);
    expect(await throttle.wait(), Duration.zero);
    expect(slept, [const Duration(milliseconds: 300)]);
  });

  test('two questions at once still wait for each other', () async {
    final slept = <Duration>[];
    final throttle = Throttle(
      const Duration(milliseconds: 500),
      now: () => Duration.zero,
      sleep: (time) async => slept.add(time),
    );
    await Future.wait([throttle.wait(), throttle.wait(), throttle.wait()]);
    expect(slept.map((time) => time.inMilliseconds), [500, 1000]);
  });

  test('the clock of a real one runs', () async {
    final throttle = Throttle(const Duration(milliseconds: 20));
    await throttle.wait();
    expect(await throttle.wait(), greaterThan(Duration.zero));
  });
}
