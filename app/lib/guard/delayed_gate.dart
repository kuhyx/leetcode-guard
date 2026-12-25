/// Whether a unit's delayed checks are offered yet (`_delayed_gate.py`).
///
/// The gate opens when every gate card was reviewed as it stands after its
/// edit. The tutor's files are not signed, so only the list may depend on this.
/// "Cannot check" is never "open".
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/twins.dart';

/// A card with no `rev` was never edited.
const _firstRev = 1;

typedef _Review = ({int rev, double at});

/// When the gate of [checks] opened, in seconds since 1970, by the tutor's
/// files in [root]: the latest of the cards' first reviews since their edit.
/// Null while it is closed.
double? gateOpenedAt(DelayedChecks checks, String root) {
  final tutor = TutorFiles(root, null);
  final cards = _cards(tutor, checks.subject);
  final reviews = _reviews(tutor, checks.subject);
  if (cards == null || reviews == null) return null;
  var opened = 0.0;
  for (final id in checks.gateCards) {
    final card = cards[id];
    if (card is! Map<String, Object?>) {
      guardLog(
        "delayed-check gate card $id is missing from the tutor's cards "
        '(subject ${checks.subject}): the gate stays closed',
      );
      return null;
    }
    if (card['suspended'] == true) return null;
    final rev = card.containsKey('rev') ? card['rev'] : _firstRev;
    if (rev is! int) return null;
    final since = [
      for (final review in reviews[id] ?? const <_Review>[])
        if (review.rev >= rev) review.at,
    ];
    if (since.isEmpty) return null;
    opened = max(opened, since.reduce(min));
  }
  return opened;
}

Map<String, Object?>? _cards(TutorFiles tutor, String subject) {
  final name = 'subjects/$subject/cards.json';
  final document = tutor.readJson(name);
  if (document is Map<String, Object?>) return document;
  if (document != null) {
    guardLog(
      'tutor cards ${tutor.folder}/$name are not an object, delayed checks '
      'closed',
    );
  }
  return null;
}

/// Every review of [subject] by card; null when the log cannot be read.
Map<String, List<_Review>>? _reviews(TutorFiles tutor, String subject) {
  final bytes = tutor.readBytes('log.jsonl');
  if (bytes == null) return null;
  final found = <String, List<_Review>>{};
  var start = 0;
  while (start < bytes.length) {
    var end = bytes.indexOf(0x0a, start);
    if (end < 0) end = bytes.length;
    final line = Uint8List.sublistView(bytes, start, end);
    start = end + 1;
    if (line.every(_isSpace)) continue;
    final Object? event;
    try {
      // The decoder would drop a byte order mark that Python refuses.
      if (line.first == 0xef) throw const FormatException('no JSON');
      event = jsonDecode(utf8.decode(line));
    } on FormatException {
      guardLog('tutor log ${tutor.folder}: skipping an unreadable line');
      continue;
    }
    if (event
        case {
          'k': 'review',
          's': final String of,
          'c': final String card,
          'rev': final int rev,
          'at': final num at,
        }
        when of == subject) {
      (found[card] ??= []).add((rev: rev, at: at / 1000));
    }
  }
  return found;
}

/// The blanks of Python's `bytes.strip`.
bool _isSpace(int byte) => byte == 0x20 || (byte >= 0x09 && byte <= 0x0d);
