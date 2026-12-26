import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/fetch_problem.dart';
import 'package:leetcode_guard/guard/coach/html_text.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';

final List<Json> _rows = golden('coach_fetch_problem').cast<Json>();

Iterable<Json> _of(String kind) => _rows.where((row) => row['kind'] == kind);

/// A server on this PC that answers every question with [status] and [body].
Future<(Uri, List<Json>)> _serve(int status, String reason, String body) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final seen = <Json>[];
  server.listen((request) async {
    seen.add({
      'body': await utf8.decodeStream(request),
      'headers': {
        for (final name in ['Content-Type', 'Referer', 'User-Agent'])
          name: request.headers.value(name),
      },
    });
    request.response
      ..statusCode = status
      // Dart's server knows no words for 429, unlike LeetCode's.
      ..reasonPhrase = reason
      ..write(body);
    await request.response.close();
  });
  return (Uri.parse('http://127.0.0.1:${server.port}/graphql'), seen);
}

/// The `usage:` part of an argparse text, which may be laid out otherwise.
String _withoutUsage(String text) => text.contains(': error: ')
    ? text.substring(text.indexOf(RegExp(r'[\w. -]+: error: ')))
    : text;

void main() {
  test('HTML reads as Python reads it', () {
    for (final row in _of('html')) {
      expect(htmlToText('${row['html']}'), row['text'], reason: '$row');
    }
  });

  test('an address or a slug gives the slug', () {
    for (final row in _of('slug')) {
      String? slug;
      String? error;
      try {
        slug = slugFrom('${row['arg']}');
      } on FormatException catch (caught) {
        error = caught.message;
      }
      expect((slug, error), (row['slug'], row['error']), reason: '$row');
    }
  });

  test('a question becomes the same markdown', () {
    for (final row in _of('render')) {
      expect(
        renderProblem(row['question']! as Json, '${row['lang']}'),
        row['text'],
      );
    }
  });

  test('the program prints the same and ends the same', () async {
    for (final row in _of('main')) {
      final out = StringBuffer();
      final err = StringBuffer();
      final fetched = row['fetched'];
      final code = await fetchProblemMain(
        (row['argv']! as List<Object?>).cast(),
        out: out,
        err: err,
        fetch: (slug) async => switch (fetched) {
          final String reason => throw FetchFailure(reason),
          _ => fetched as Json?,
        },
      );
      expect(code, row['code'], reason: '$row');
      expect(_withoutUsage('$err'), _withoutUsage('${row['err']}'));
      if ('${row['out']}'.startsWith('usage: ')) {
        expect(
          '$out',
          startsWith('usage: leetcode-coach fetch [-h] [--lang LANG]'),
        );
        expect('$out', contains('Fetch a LeetCode problem statement'));
      } else {
        expect('$out', row['out']);
      }
    }
  });

  test('LeetCode is asked the same, and its answer understood', () async {
    expect('$problemAddress', _of('address').single['address']);
    for (final row in _of('wire')) {
      final (address, seen) = await _serve(
        row['status']! as int,
        '${row['error'] ?? 'OK'}'.split(': ').last,
        '${row['answer']}',
      );
      Json? question;
      String? error;
      try {
        question = await fetchProblem('two-sum', address: address);
      } on FetchFailure catch (caught) {
        error = caught.message;
      }
      expect(seen.single, row['seen']);
      // Python dies of an answer without data; here it is a failure as well.
      final expected = row.containsKey('crash')
          ? 'the answer holds no data'
          : row['error'];
      expect(question, row['question']);
      expect(error, expected);
    }
  });

  test('no network and no answer are failures with a reason', () async {
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final gone = Uri.parse('http://127.0.0.1:${free.port}/');
    await free.close();
    Future<String> failure(Uri address) async {
      try {
        await fetchProblem(
          'x',
          address: address,
          timeout: const Duration(milliseconds: 300),
        );
      } on FetchFailure catch (caught) {
        return '$caught';
      }
      return 'none';
    }

    expect(
      await failure(gone),
      '<urlopen error [Errno 111] Connection refused>',
    );
    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(silent.close);
    // Held on to: a socket nobody holds is closed as soon as memory is freed.
    final held = <Socket>[];
    silent.listen(held.add);
    expect(
      await failure(Uri.parse('http://127.0.0.1:${silent.port}/')),
      'The read operation timed out',
    );
    expect(held, hasLength(1));
    held.single.destroy();
    final rude = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(rude.close);
    rude.listen((socket) => socket.destroy());
    expect(
      await failure(Uri.parse('http://127.0.0.1:${rude.port}/')),
      startsWith('<urlopen error '),
    );
    final proxy = await failure(Uri.parse('http://no.such.host.invalid/'));
    expect(proxy, anyOf(startsWith('<urlopen error '), contains('timed out')));
  });

  test('the usual address is the one asked, here through a proxy', () async {
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => proxy.close(force: true));
    final asked = <String>[];
    proxy.listen((request) async {
      asked.add('${request.method} ${request.uri}');
      request.response.statusCode = 403;
      await request.response.close();
    });
    await HttpOverrides.runWithHttpOverrides(
      () => expectLater(
        fetchProblem('two-sum'),
        throwsA(
          isA<FetchFailure>().having(
            (failure) => failure.message,
            'message',
            startsWith('<urlopen error HttpException'),
          ),
        ),
      ),
      _Through(proxy.port),
    );
    expect(asked.single, startsWith('CONNECT '));
  });
}

/// Every client made meanwhile goes through the proxy on [port].
class _Through extends HttpOverrides {
  new(this.port);

  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = (_) => 'PROXY 127.0.0.1:$port';
}
