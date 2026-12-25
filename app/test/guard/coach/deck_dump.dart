import 'dart:convert';
import 'dart:io';

/// What `scripts/dart_parity_ce_anki.py` tells about a deck file, read with
/// `unzip` and `sqlite3`: each value as its type and its bytes.
Map<String, dynamic> dumpDeck(String path) {
  final work = Directory.systemTemp.createTempSync('dump');
  try {
    List<int> unzip(List<String> arguments) {
      final result = Process.runSync('unzip', arguments, stdoutEncoding: null);
      if (result.exitCode != 0) throw StateError('unzip: ${result.stderr}');
      return result.stdout as List<int>;
    }

    final database = '${work.path}/db';
    File(database).writeAsBytesSync(unzip(['-p', path, 'collection.anki2']));
    List<String> query(String sql) {
      final result = Process.runSync('sqlite3', [
        '-init',
        '/dev/null',
        '-list',
        '-noheader',
        database,
        sql,
      ]);
      if (result.exitCode != 0) throw StateError('sqlite3: ${result.stderr}');
      return const LineSplitter().convert(result.stdout as String);
    }

    return {
      'names': const LineSplitter().convert(utf8.decode(unzip(['-Z1', path]))),
      'media': utf8.decode(unzip(['-p', path, 'media'])),
      'schema': [
        for (final line in query(
          'SELECT type, name, tbl_name, hex(sql) FROM sqlite_master '
          'ORDER BY rowid',
        ))
          line.split('|'),
      ],
      for (final table in ['col', 'notes', 'cards', 'revlog', 'graves'])
        table: query(
          'SELECT ${_typed(query(_columns(table)))} FROM $table '
          'ORDER BY rowid',
        ),
    };
  } finally {
    work.deleteSync(recursive: true);
  }
}

String _columns(String table) => "SELECT name FROM pragma_table_info('$table')";

// One text for a row: each column as its type and its bytes.
String _typed(List<String> columns) =>
    [for (final c in columns) "typeof($c) || ':' || hex($c)"]
        .join(" || ' ' || ");

/// A row of `col` with its texts readable and its JSON as values.
List<Object?> colValues(String row) => [
  for (final part in row.split(' '))
    if (part.split(':') case ['text', final hex])
      jsonDecode(
        utf8.decode([
          for (var at = 0; at < hex.length; at += 2)
            int.parse(hex.substring(at, at + 2), radix: 16),
        ]),
      )
    else
      part,
];
