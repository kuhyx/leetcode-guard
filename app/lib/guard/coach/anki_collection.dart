/// The database inside an Anki deck file, as SQL text: the tables and rows
/// that the `genanki` package makes for `leetcode_coach/make_cards.py`.
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// The deck. Its id never changes: every file imports into the same deck.
const deckId = 1695042117001;

/// The name of the deck.
const deckName = 'LeetCode';

/// The note type. Its id never changes either.
const modelId = 1695042117002;

/// The name of the note type.
const modelName = 'LeetCode coach (basic)';

/// The fields of the note type.
const modelFields = ['Front', 'Back', 'Problem'];

/// The front side of its cards.
const modelFront =
    '{{Front}}<br><br>'
    "<span style='font-size:70%;color:#888'>{{Problem}}</span>";

/// The back side of its cards.
const modelBack = '{{FrontSide}}<hr id=answer>{{Back}}';

/// The style of its cards.
const modelStyle =
    '.card { font-family: sans-serif; font-size: 22px; text-align: center; }';

/// One note: escaped texts, and the id by which an import knows it again.
typedef DeckNote = ({String guid, String front, String back});

const _schema = '''
CREATE TABLE col (
    id              integer primary key,
    crt             integer not null,
    mod             integer not null,
    scm             integer not null,
    ver             integer not null,
    dty             integer not null,
    usn             integer not null,
    ls              integer not null,
    conf            text not null,
    models          text not null,
    decks           text not null,
    dconf           text not null,
    tags            text not null
);
CREATE TABLE notes (
    id              integer primary key,   /* 0 */
    guid            text not null,         /* 1 */
    mid             integer not null,      /* 2 */
    mod             integer not null,      /* 3 */
    usn             integer not null,      /* 4 */
    tags            text not null,         /* 5 */
    flds            text not null,         /* 6 */
    sfld            integer not null,      /* 7 */
    csum            integer not null,      /* 8 */
    flags           integer not null,      /* 9 */
    data            text not null          /* 10 */
);
CREATE TABLE cards (
    id              integer primary key,   /* 0 */
    nid             integer not null,      /* 1 */
    did             integer not null,      /* 2 */
    ord             integer not null,      /* 3 */
    mod             integer not null,      /* 4 */
    usn             integer not null,      /* 5 */
    type            integer not null,      /* 6 */
    queue           integer not null,      /* 7 */
    due             integer not null,      /* 8 */
    ivl             integer not null,      /* 9 */
    factor          integer not null,      /* 10 */
    reps            integer not null,      /* 11 */
    lapses          integer not null,      /* 12 */
    left            integer not null,      /* 13 */
    odue            integer not null,      /* 14 */
    odid            integer not null,      /* 15 */
    flags           integer not null,      /* 16 */
    data            text not null          /* 17 */
);
CREATE TABLE revlog (
    id              integer primary key,
    cid             integer not null,
    usn             integer not null,
    ease            integer not null,
    ivl             integer not null,
    lastIvl         integer not null,
    factor          integer not null,
    time            integer not null,
    type            integer not null
);
CREATE TABLE graves (
    usn             integer not null,
    oid             integer not null,
    type            integer not null
);
CREATE INDEX ix_notes_usn on notes (usn);
CREATE INDEX ix_cards_usn on cards (usn);
CREATE INDEX ix_revlog_usn on revlog (usn);
CREATE INDEX ix_cards_nid on cards (nid);
CREATE INDEX ix_cards_sched on cards (did, queue, due);
CREATE INDEX ix_revlog_cid on revlog (cid);
CREATE INDEX ix_notes_csum on notes (csum);
''';

// The settings of the collection.
const _conf =
    '{"activeDecks":[1],"addToCur":true,"collapseTime":1200,"curDeck":1,'
    '"curModel":"1425279151691","dueCounts":true,"estTimes":true,'
    '"newBury":true,"newSpread":0,"nextPos":1,"sortBackwards":false,'
    '"sortType":"noteFld","timeLim":0}';

// The options of the decks.
const _deckConf =
    '{"1":{"autoplay":true,"id":1,"lapse":{"delays":[10],"leechAction":0,'
    '"leechFails":8,"minInt":1,"mult":0},"maxTaken":60,"mod":0,'
    '"name":"Default","new":{"bury":true,"delays":[1,10],"initialFactor":2500,'
    '"ints":[1,4,7],"order":1,"perDay":20,"separate":true},"replayq":true,'
    '"rev":{"bury":true,"ease4":1.3,"fuzz":0.05,"ivlFct":1,"maxIvl":36500,'
    '"minSpace":1,"perDay":100},"timer":0,"usn":0}}';

// The decks: Anki's own empty one, and ours.
const _decks =
    '{"1":{"collapsed":false,"conf":1,"desc":"","dyn":0,"extendNew":10,'
    '"extendRev":50,"id":1,"lrnToday":[0,0],"mod":1425279151,'
    '"name":"Default","newToday":[0,0],"revToday":[0,0],"timeToday":[0,0],'
    '"usn":0},"$deckId":{"collapsed":false,"conf":1,"desc":"","dyn":0,'
    '"extendNew":0,"extendRev":50,"id":$deckId,"lrnToday":[163,2],'
    '"mod":1425278051,"name":"$deckName","newToday":[163,2],'
    '"revToday":[163,0],"timeToday":[163,23598],"usn":-1}}';

const _latexStart = r'''
\documentclass[12pt]{article}
\special{papersize=3in,5in}
\usepackage[utf8]{inputenc}
\usepackage{amssymb,amsmath}
\pagestyle{empty}
\setlength{\parindent}{0in}
\begin{document}
''';

Json _model(int seconds) => {
  'css': modelStyle,
  'did': deckId,
  'flds': [
    for (final (at, name) in modelFields.indexed)
      {
        'name': name,
        'ord': at,
        'font': 'Liberation Sans',
        'media': const <Object>[],
        'rtl': false,
        'size': 20,
        'sticky': false,
      },
  ],
  'id': '$modelId',
  'latexPost': r'\end{document}',
  'latexPre': _latexStart,
  'latexsvg': false,
  'mod': seconds,
  'name': modelName,
  // A card needs its front or its problem.
  'req': [
    [
      0,
      'any',
      [0, 2],
    ],
  ],
  'sortf': 0,
  'tags': const <Object>[],
  'tmpls': [
    {
      'name': 'Card 1',
      'qfmt': modelFront,
      'afmt': modelBack,
      'ord': 0,
      'bafmt': '',
      'bqfmt': '',
      'bfont': '',
      'bsize': 0,
      'did': null,
    },
  ],
  'type': 0,
  'usn': -1,
  'vers': const <Object>[],
};

/// [text] as an SQL value. Hex, so that no quote, line end, NUL or separator
/// in it can mean anything to SQL or to the `sqlite3` program.
String sqlText(String text) {
  final hex = [
    for (final byte in utf8.encode(text))
      byte.toRadixString(16).padLeft(2, '0'),
  ].join();
  return "CAST(X'$hex' AS TEXT)";
}

/// The SQL that makes the whole database: [notes] about the problem [slug],
/// each with its one card, made at [now].
String collectionSql(String slug, List<DeckNote> notes, DateTime now) {
  final seconds = now.millisecondsSinceEpoch ~/ 1000;
  var id = now.millisecondsSinceEpoch;
  // genanki names a note type only when a note uses it.
  final models = {if (notes.isNotEmpty) '$modelId': _model(seconds)};
  final sql = StringBuffer('BEGIN;')
    ..write(_schema)
    ..writeln(
      'INSERT INTO col VALUES(null, 1411124400, 1425279151694, '
      '1425279151690, 11, 0, 0, 0, ${sqlText(_conf)}, '
      '${sqlText(plainJson(models))}, '
      "${sqlText(_decks)}, ${sqlText(_deckConf)}, '{}');",
    );
  for (final (:guid, :front, :back) in notes) {
    final note = id++;
    final card = id++;
    sql
      ..writeln(
        'INSERT INTO notes VALUES($note, ${sqlText(guid)}, $modelId, '
        '$seconds, -1, ${sqlText(' leetcode $slug ')}, '
        '${sqlText([front, back, slug].join('\x1f'))}, ${sqlText(front)}, '
        "0, 0, '');",
      )
      ..writeln(
        'INSERT INTO cards VALUES($card, $note, $deckId, 0, $seconds, -1, '
        "0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, '');",
      );
  }
  return (sql..writeln('COMMIT;')).toString();
}
