import 'dart:io';

import 'package:leetcode_guard/guard/coach/anki_collection.dart';
import 'package:leetcode_guard/guard/coach/anki_package.dart';
import 'package:leetcode_guard/guard/coach/html_unescape.dart';
import 'package:test/test.dart';

import '../golden.dart';
import 'deck_dump.dart';

final _now = DateTime.fromMillisecondsSinceEpoch(1766663401250);

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('deck'));
  tearDown(() => folder.deleteSync(recursive: true));

  test('the deck file holds what genanki writes', () async {
    for (final row in golden(
      'coach_anki_package',
    ).cast<Map<String, dynamic>>()) {
      final slug = row['slug'] as String;
      final notes = <DeckNote>[
        for (final card in row['cards'] as List<dynamic>)
          if (card case {
            'front': final String front,
            'back': final String back,
          })
            (
              guid: noteGuid(slug, htmlUnescape(front)),
              front: front,
              back: back,
            ),
      ];
      expect([for (final note in notes) note.guid], row['guids']);
      final path = '${folder.path}/deck.apkg';
      await writeDeckFile(path, slug, notes, now: _now);
      final got = dumpDeck(path);
      final want = row['file'] as Map<String, dynamic>;
      expect(
        colValues((got.remove('col') as List<String>).single),
        colValues((want.remove('col') as List<dynamic>).single as String),
      );
      expect(got, want, reason: slug);
      expect(folder.listSync(), hasLength(1));
    }
  });

  test('text cannot end its SQL value', () {
    expect(sqlText("a'\n\x00\x1f"), "CAST(X'61270a001f' AS TEXT)");
  });

  group('no deck file', () {
    Future<void> fails(ProgramRunner run, String reason, {String? slug}) async {
      final path = '${folder.path}/deck.apkg';
      File(path).writeAsStringSync('older');
      await expectLater(
        writeDeckFile(path, slug ?? 'x', const [], now: _now, run: run),
        throwsA(
          isA<DeckFileError>().having(
            (e) => '$e',
            'message',
            allOf(contains(path), contains(reason)),
          ),
        ),
      );
      expect(File(path).readAsStringSync(), 'older');
      expect(folder.listSync(), hasLength(1));
    }

    for (final program in ['sqlite3', 'zip']) {
      ProgramRunner only(ProgramRunner instead) =>
          (name, arguments, where) => name == program
          ? instead(name, arguments, where)
          : runProgram(name, arguments, where);

      test('without $program', () async {
        await fails(
          only((name, a, where) => runProgram('no-such-$name', a, where)),
          '`$program` does not start',
        );
      });

      test('when $program fails', () async {
        await fails(
          only((_, _, _) async => ProcessResult(0, 3, '', 'boom')),
          '`$program` ended with 3: boom',
        );
      });

      test('when $program makes nothing', () async {
        await fails(
          only((_, _, _) async => ProcessResult(0, 0, '', '')),
          '`$program` ended with 0',
        );
      });
    }

    test('for a slug with a space', () async {
      await fails(runProgram, 'contains a space', slug: 'two sum');
    });
  });
}
