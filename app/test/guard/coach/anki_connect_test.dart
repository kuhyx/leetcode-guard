import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/anki_connect.dart';
import 'package:leetcode_guard/guard/coach/html_unescape.dart';
import 'package:test/test.dart';

import '../golden.dart';
import 'replay.dart';

AnkiConnect _answers(String answer) => AnkiConnect((_) async => answer);

void main() {
  test('references are read as Python reads them', () {
    for (final row in golden(
      'coach_html_unescape',
    ).cast<Map<String, dynamic>>()) {
      expect(
        htmlUnescape(row['text'] as String),
        row['want'],
        reason: row['text'] as String,
      );
    }
  });

  test('a push sends what Python sends', () async {
    for (final row in golden(
      'coach_anki_connect',
    ).cast<Map<String, dynamic>>()) {
      final replay = Replay(row['calls'] as List<dynamic>);
      final anki = AnkiConnect(replay.send);
      Object got;
      try {
        await anki.ensureModel(
          name: 'M',
          fields: ['F', 'G'],
          qfmt: 'q',
          afmt: 'a',
          css: 'css',
        );
        final counts = await anki.syncNotes(
          row['deck'] as String,
          'M',
          row['slug'] as String,
          (row['cards'] as List<dynamic>).cast(),
          replace: row['replace'] as bool,
        );
        await anki.sync();
        got = [counts.added, counts.updated, counts.deleted];
      } on AnkiConnectError catch (error) {
        got = '$error';
      }
      expect(got, row['want']);
      replay.check('${row['deck']} ${row['want']}');
    }
  });

  test('Anki is open only when the add-on answers', () async {
    final log = catchLog();
    expect(await _answers('{"result": 6, "error": null}').available(), isTrue);
    expect(await _answers('{"result": null}').available(), isFalse);
    expect(await _answers('{"error": "no"}').available(), isFalse);
    expect(log.single, contains('version: no'));
    // Something else on the port is not "Anki is closed".
    for (final other in ['<html>', '[1]']) {
      await expectLater(_answers(other).available(), throwsFormatException);
    }
  });

  test('an answer of the wrong shape is an error', () async {
    await expectLater(
      _answers(
        '{"result": 1}',
      ).ensureModel(name: 'M', fields: const [], qfmt: '', afmt: '', css: ''),
      throwsFormatException,
    );
    final odd = AnkiConnect(
      (body) async => switch (jsonDecode(body)) {
        {'action': 'findNotes'} => '{"result": [1]}',
        {'action': 'notesInfo'} => '{"result": [{}]}',
        _ => '{"result": null}',
      },
    );
    await expectLater(
      odd.syncNotes('D', 'M', 's', const [], replace: false),
      throwsFormatException,
    );
  });

  group('the real sender', () {
    Future<Uri> serve(Future<void> Function(HttpRequest) answer) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen(answer);
      return Uri.http('127.0.0.1:${server.port}');
    }

    test('posts the body with its length', () async {
      final address = await serve((request) async {
        final body = await utf8.decodeStream(request);
        expect(request.method, 'POST');
        expect(request.contentLength, utf8.encode(body).length);
        expect(request.headers.contentType?.mimeType, 'application/json');
        expect(request.persistentConnection, isFalse);
        request.response.write('got $body');
        await request.response.close();
      });
      expect(await ankiSender(address: address)('ż'), isNotEmpty);
      expect(ankiAddress.toString(), 'http://127.0.0.1:8765');
    });

    test('takes an HTTP error for no answer', () async {
      final address = await serve((request) async {
        request.response.statusCode = 500;
        await request.response.close();
      });
      await expectLater(
        ankiSender(address: address)('{}'),
        throwsA(isA<HttpException>()),
      );
    });

    test('gives up after its timeout', () async {
      final address = await serve((_) async {});
      await expectLater(
        ankiSender(
          address: address,
          timeout: const Duration(milliseconds: 200),
        )('{}'),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('says that nothing listens', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final address = Uri.http('127.0.0.1:${server.port}');
      await server.close(force: true);
      catchLog();
      expect(
        await AnkiConnect(ankiSender(address: address)).available(),
        isFalse,
      );
    });
  });
}
