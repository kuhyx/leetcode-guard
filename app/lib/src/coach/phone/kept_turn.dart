/// A turn the phone answered, kept on the device until the PC has it.
library;

import 'dart:convert';

import 'package:leetcode_guard/src/model/json_read.dart';

/// The kept turns' key.
const kTurnsKey = 'coach.phone_turns';

/// One turn: what `phone_turn` carries, and the rid it goes under.
class KeptTurn {
  /// Creates the turn.
  const new({
    required this.rid,
    required this.session,
    required this.kind,
    required this.by,
    required this.at,
    required this.reply,
    this.text,
    this.said = false,
    this.refused = false,
  });

  /// The rid of the request the phone answered.
  final String rid;

  /// The session it belongs to.
  final String session;

  /// `chat` or `hint`.
  final String kind;

  /// `claude` or `local` (the small model).
  final String by;

  /// Unix ms.
  final int at;

  /// The phone's checked answer.
  final String reply;

  /// kuhy's line (`chat` only).
  final String? text;

  /// The PC already has kuhy's line.
  final bool said;

  /// The PC did not take it; it is not sent again.
  final bool refused;

  /// The `phone_turn` body.
  Json get body => {
    'session': session,
    'kind': kind,
    'by': by,
    'at': at,
    'reply': reply,
    if (kind == 'chat') 'text': text ?? '',
    if (said) 'said': true,
  };

  /// This turn under another [rid], or marked [refused].
  KeptTurn copyWith({String? rid, bool? refused}) => KeptTurn(
    rid: rid ?? this.rid,
    session: session,
    kind: kind,
    by: by,
    at: at,
    reply: reply,
    text: text,
    said: said,
    refused: refused ?? this.refused,
  );
}

/// [turns] as stored.
String encodeTurns(List<KeptTurn> turns) => jsonEncode([
  for (final t in turns)
    {'rid': t.rid, ...t.body, 'text': t.text, 'refused': t.refused},
]);

/// The stored turns; an unreadable one is dropped, not the rest.
List<KeptTurn> decodeTurns(String? raw) {
  if (raw == null) return const [];
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return const [];
  }
  return [
    for (final row in readObjects<Json>(decoded, (m) => m) ?? const <Json>[])
      if ((
            readString(row['rid']),
            readString(row['session']),
            readString(row['kind']),
            readString(row['by']),
            readInt(row['at']),
            readString(row['reply']),
          )
          case (
            final String rid,
            final String session,
            final String kind,
            final String by,
            final int at,
            final String reply,
          ))
        KeptTurn(
          rid: rid,
          session: session,
          kind: kind,
          by: by,
          at: at,
          reply: reply,
          text: readString(row['text']),
          said: readBool(row['said']) ?? false,
          refused: readBool(row['refused']) ?? false,
        ),
  ];
}
