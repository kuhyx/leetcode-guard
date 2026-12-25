import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/toolbox_cards.dart';
import 'package:leetcode_guard/guard/coach/toolbox_cards_cli.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

Json _load(String path) => switch (jsonDecode(File(path).readAsStringSync())) {
  final Json data => data,
  _ => throw const FormatException('no object'),
};

void main() {
  late String path;
  late Json box;
  setUp(() {
    final rows = golden('coach_toolbox_cards').cast<Json>();
    box = rows.first['box']! as Json;
    path = '${tempHome().home}/toolbox.json';
    File(path).writeAsStringSync(jsonEncode(box));
  });

  test('the command line does what Python does', () {
    catchLog();
    for (final row in golden('coach_toolbox_cards').cast<Json>().skip(1)) {
      File(path).writeAsStringSync(jsonEncode(box));
      final before = File(path).readAsStringSync();
      final out = StringBuffer();
      final err = <String>[];
      final code = toolboxCardsMain(
        (row['args']! as List).cast<String>(),
        path: path,
        load: _load,
        out: (text) {
          if (!text.startsWith('usage:')) out.writeln(text);
        },
        err: err.add,
      );
      final said = err.join('\n');
      expect(code, row['code'], reason: '$row');
      expect('$out', row['out'], reason: '$row');
      expect(
        said.startsWith('usage:') ? said.split('\n').last : said,
        row['err'],
        reason: '$row',
      );
      // Python wrote the file in the golden only when it added an entry.
      final after = File(path).readAsStringSync();
      expect(after == before ? null : after, row['file'], reason: '$row');
    }
  });

  test('the cards block is read and delivered as Python does', () async {
    catchLog();
    for (final row in golden('coach_local_cards').cast<Json>()) {
      final (shown, payload) = splitCards(row['reply']! as String);
      expect(shown, row['shown'], reason: '$row');
      expect(payload, row['payload'], reason: '$row');
      if (payload == null) continue;
      final seen = <String>[];
      final (taken, said) = await deliverCards(
        payload,
        build: (cards) async {
          seen.add(cards);
          return (exitCode: seen.length - 1, output: ' made\nwarn \n');
        },
        toolboxPath: path,
        load: _load,
      );
      expect(
        {
          'ok': [taken, said],
        },
        row['got'],
        reason: '$row',
      );
      expect(seen, row['input'], reason: '$row');
    }
  });

  test('a toolbox list of other things is refused', () async {
    await expectLater(
      deliverCards(
        {
          'toolbox': [1],
        },
        build: (cards) async => (exitCode: 0, output: ''),
        toolboxPath: path,
        load: _load,
      ),
      throwsFormatException,
    );
    expect(const UnknownEntry('x').toString(), "'x'");
  });
}
