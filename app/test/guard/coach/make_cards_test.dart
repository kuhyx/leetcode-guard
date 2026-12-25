import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/anki_connect.dart';
import 'package:leetcode_guard/guard/coach/make_cards.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import 'deck_dump.dart';
import 'replay.dart';

final _now = DateTime.fromMillisecondsSinceEpoch(1766663401250);

List<Json> _cardList(Object? list) => (list! as List<dynamic>).cast();

/// The rules as Python answered for this row; a missing answer means that it
/// raised.
CardRules _rules(Map<String, dynamic> row) => (
  validate: (_, _) => (row['errors']! as List<dynamic>).cast(),
  table: (_) => row['table']! as String,
  escaped: (_) => _cardList(row['escaped']),
);

final CardRules _plain = (
  validate: (_, _) => const [],
  table: (_) => 'table',
  escaped: (cards) => cards,
);

void main() {
  late Directory home;
  setUp(() => home = Directory.systemTemp.createTempSync('cards'));
  tearDown(() => home.deleteSync(recursive: true));

  Map<String, dynamic> packs(String folder) {
    final decks = Directory('$folder/anki');
    return {
      if (decks.existsSync())
        for (final file in decks.listSync())
          file.uri.pathSegments.last: dumpDeck(file.path)
            ..remove('schema')
            ..remove('col'),
    };
  }

  test('the command does what Python does', () async {
    catchLog();
    final rows = golden('coach_make_cards').cast<Map<String, dynamic>>();
    for (final (at, row) in rows.indexed) {
      final here = Directory('${home.path}/$at')..createSync();
      final folder = '${here.path}/${row['base']}';
      final text = row['text'] as String;
      final input = File('${here.path}/in.json')..writeAsStringSync(text);
      final replay = Replay(row['calls'] as List<dynamic>);
      final out = StringBuffer();
      final err = StringBuffer();
      final events = <Object>[];
      final code = await makeCardsCommand(
        [
          for (final arg in row['args'] as List<dynamic>)
            (arg as String).replaceAll('IN', input.path),
        ],
        delivery: CardDelivery(
          folder: folder,
          anki: AnkiConnect(replay.send),
          rules: _rules(row),
          now: () => _now,
        ),
        appendCurrent: (event, fields) => events.add([event, fields]),
        input: Stream.value(utf8.encode(text)),
        out: out.writeln,
        err: err.writeln,
      );
      final what = '$at ${row['args']} $text';
      String shown(StringBuffer lines) =>
          '$lines'.replaceAll(here.path, 'HOME');
      expect(code, row['code'], reason: '$what\n$err');
      expect(shown(out), row['out'], reason: what);
      // A null `err` is a Python traceback.
      if (row['err'] != null) expect(shown(err), row['err'], reason: what);
      expect(events, row['events'], reason: what);
      replay.check(what);
      final tsv = File('$folder/cards.tsv');
      final written = tsv.existsSync() ? tsv.readAsStringSync() : null;
      // Python writes the rows before the one it cannot write; Dart none.
      if (row['err'] != null || written != null) {
        expect(written, row['tsv'], reason: what);
      }
      expect(packs(folder), row['packs'], reason: what);
    }
  });

  CardDelivery delivery(AnkiSend send, [CardRules? rules]) => CardDelivery(
    folder: cardsFolder(home.path),
    anki: AnkiConnect(send),
    rules: rules ?? _plain,
  );

  test('deliver asks whether Anki is open', () async {
    catchLog();
    final line =
        await delivery((_) async => throw const SocketException('refused'))
            .deliver('two-sum', [
              {'front': 'f', 'back': 'b'},
            ]);
    expect(
      line,
      startsWith('1 cards -> ${home.path}/data/learn/leetcode/anki'),
    );
    expect(shellWord(''), "''");
  });

  test('slugs and input that are no text end with 1', () async {
    Future<(int, String)> command(String text) async {
      final err = StringBuffer();
      final code = await makeCardsCommand(
        ['--dry-run', '-'],
        delivery: delivery((_) async => ''),
        appendCurrent: (_, _) => fail('nothing was delivered'),
        input: Stream.value(utf8.encode(text)),
        out: (_) {},
        err: err.writeln,
      );
      return (code, '$err');
    }

    expect((await command('{"slug": "x", "cards": []}')).$1, 0);
    final (code, err) = await command('{"slug": [1]}');
    expect(code, 1);
    expect(err, contains('the slug is no text'));
  });

  test('the command prints to the process streams by default', () async {
    Future<int> command(List<String> args) => makeCardsCommand(
      args,
      delivery: delivery((_) async => ''),
      appendCurrent: (_, _) => fail('nothing was delivered'),
      input: Stream.value(utf8.encode('{}')),
    );

    expect(await command([]), 1);
    expect(await command(['--dry-run', '-']), 0);
  });
}
