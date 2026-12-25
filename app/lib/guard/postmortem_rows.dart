/// One post-mortem revision as the rows the app draws (`_postmortem_rows.py`).
///
/// A wrong-typed field reads as null or an empty string and a row that is no
/// object is dropped. Display only.
library;

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Characters of a finding kept; the snapshot is pushed every minute.
const findingCap = 400;

/// Characters of a card front kept.
const frontCap = 200;

/// [value] as text of at most [cap] code points; a cut ends in an ellipsis.
String clip(Object? value, int cap) {
  if (value is! String) return '';
  if (value.runes.length <= cap) return value;
  return '${String.fromCharCodes(value.runes.take(cap - 1))}…';
}

/// [value] when it is a whole number of at least zero.
int? count(Object? value) => value is int && value >= 0 ? value : null;

/// [value] when it is a `[k, n]` rate.
List<int>? pair(Object? value) {
  if (value case [final k, final n]) {
    if ((count(k), count(n)) case (final int k, final int n)) return [k, n];
  }
  return null;
}

/// The objects in [value]; empty when it is no list.
List<Json> objects(Object? value) =>
    value is List ? value.whereType<Json>().toList() : [];

List<String> _strings(Object? value) =>
    value is List ? value.whereType<String>().toList() : [];

/// One grid row. Throws [FormatException] for a `phase` that is a list or an
/// object: Python raises there, and the whole section is unknown.
Json problemRow(Json row) {
  final phase = row['phase'];
  if (phase is List || phase is Map) {
    throw FormatException('unhashable phase', phase);
  }
  return {
    'slug': clip(row['slug'], frontCap),
    'tries': count(row['tries']),
    'minutes': count(row['minutes']),
    'one_shot': row['one_shot'] == true,
    'phase': phase == 'pre' || phase == 'post' ? phase : null,
    'finding': clip(row['finding'], findingCap),
  };
}

/// Whether Python's `or` would take [value].
bool _truthy(Object? value) => switch (value) {
  null || false || 0 || '' => false,
  final List<Object?> list => list.isNotEmpty,
  final Map<Object?, Object?> map => map.isNotEmpty,
  _ => true,
};

/// [value] as Python's `str()`, as far as card ids go.
String _id(Object? value) => switch (value) {
  null => 'None',
  true => 'True',
  false => 'False',
  final String text => text,
  final double number => pythonFloat(number),
  _ => plainJson(value),
};

Json _chip(String kind, Object? front, Object? finding, [Object? usedBy]) => {
  'kind': kind,
  'front': clip(front, frontCap),
  'finding': clip(finding, findingCap),
  'used_by': _strings(usedBy),
};

/// New, edited, suspended, then kept cards of [revision]; an unchanged card is
/// not a chip.
List<Json> cardChips(Json revision) {
  final cards = objects(revision['cards']);
  final applied = revision['applied'];
  final reasons = {
    if (applied is Json)
      for (final item in objects(applied['suspended']))
        _id(item['id']): item['reason'],
  };
  List<Json> changed(String change) => [
    for (final card in cards)
      if (card['change'] == change) card,
  ];
  return [
    for (final card in objects(revision['new_cards']))
      _chip('new', card['front'], card['why']),
    for (final card in changed('edit'))
      _chip(
        'edited',
        _truthy(card['new_front']) ? card['new_front'] : card['front'],
        card['finding'],
      ),
    for (final card in changed('suspend'))
      _chip('suspended', card['front'], switch (reasons[_id(card['id'])]) {
        final reason when _truthy(reason) => reason,
        _ => card['finding'],
      }),
    for (final card in changed('kept'))
      _chip('kept', card['front'], card['finding'], card['used_by']),
  ];
}
