/// Writes an Anki deck file (`.apkg`) as the `genanki` package does for
/// `leetcode_coach/make_cards.py`.
///
/// The file is a zip of an SQLite database. The programs `sqlite3` and `zip`
/// make it, in a folder of its own next to the target: only a finished file
/// gets the name.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:leetcode_guard/guard/coach/anki_collection.dart';

/// Runs [program] in [folder] to its end; the default is [runProgram].
typedef ProgramRunner = Future<ProcessResult> Function(
  String program,
  List<String> arguments,
  String folder,
);

/// The real [ProgramRunner].
Future<ProcessResult> runProgram(
  String program,
  List<String> arguments,
  String folder,
) => Process.run(program, arguments, workingDirectory: folder);

/// Why there is no deck file.
class DeckFileError implements Exception {
  /// The file at [path] was not made because of [reason].
  const new(this.path, this.reason);

  /// The file that was wanted.
  final String path;

  /// What went wrong.
  final String reason;

  @override
  String toString() => 'cannot make the deck file $path: $reason';
}

const _digits =
    'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
    r'!#$%&()*+,-./:;<=>?@[]^_`{|}~';

/// The id of the note about [slug] with the unescaped [front]: the first 8
/// bytes of a SHA-256 in Anki's base 91 (`genanki.guid_for`). A note with an
/// id that Anki knows is updated, any other is added.
String noteGuid(String slug, String front) {
  final bytes = sha256.convert(utf8.encode('${slug}__$front')).bytes.take(8);
  final base = BigInt.from(_digits.length);
  var rest = bytes.fold(
    BigInt.zero,
    (sum, byte) => (sum << 8) + BigInt.from(byte),
  );
  var guid = '';
  while (rest > BigInt.zero) {
    guid = _digits[(rest % base).toInt()] + guid;
    rest ~/= base;
  }
  return guid;
}

/// Writes [notes] about the problem [slug], made at [now], to [path]. Throws
/// a [DeckFileError] when a program is missing or fails; a file that was at
/// [path] is then still as it was.
Future<void> writeDeckFile(
  String path,
  String slug,
  List<DeckNote> notes, {
  required DateTime now,
  ProgramRunner run = runProgram,
}) async {
  if (slug.contains(' ')) {
    throw DeckFileError(
      path,
      'Tag "$slug" contains a space; this is not allowed!',
    );
  }
  final target = File(path);
  final work = target.parent.createTempSync('.making-');
  Future<void> made(String name, String program, List<String> arguments) async {
    final ProcessResult result;
    try {
      result = await run(program, arguments, work.path);
    } on ProcessException catch (error) {
      throw DeckFileError(
        path,
        'the program `$program` does not start (${error.message}); '
        'is it installed?',
      );
    }
    if (result.exitCode != 0 || !File('${work.path}/$name').existsSync()) {
      throw DeckFileError(
        path,
        '`$program` ended with ${result.exitCode}: '
        '${'${result.stderr}${result.stdout}'.trim()}',
      );
    }
  }

  try {
    File('${work.path}/deck.sql')
        .writeAsStringSync(collectionSql(slug, notes, now));
    File('${work.path}/media').writeAsStringSync('{}');
    // Without -init the program would first run the user's own ~/.sqliterc.
    await made('collection.anki2', 'sqlite3', const [
      '-init',
      '/dev/null',
      '-bail',
      'collection.anki2',
      '.read deck.sql',
    ]);
    // -MM: a missing file is an error and not just left out.
    await made('deck.zip', 'zip', const [
      '-q',
      '-X',
      '-0',
      '-MM',
      'deck.zip',
      'collection.anki2',
      'media',
    ]);
    File('${work.path}/deck.zip').renameSync(path);
  } finally {
    work.deleteSync(recursive: true);
  }
}
