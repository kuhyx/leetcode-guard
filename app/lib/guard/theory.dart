/// Has the tutor taught a unit's theory yet (`_theory.py`)?
///
/// The theory comes first, then the unit's problems. "Done" here is every live
/// card of the unit's modules taught once. The signed module rows are stricter
/// (they want a review too) and those alone decide and pay: the files read
/// here are not signed, so **they are only ever shown**.
///
/// - `subjects/<subject>/cards.json` has the module of each card. A module the
///   tutor has not opened yet has no cards, and reads as pending.
/// - `log.jsonl` has a line each time a card is taught or taken back. The last
///   line about a card wins.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

/// What the tutor's cards say at one moment. Each file is read once, and only
/// when it is needed.
class TutorCards {
  /// The cards in the folder of [tutor].
  new(this.tutor);

  /// The tutor's files.
  final TutorFiles tutor;

  /// Every taught (subject, card); null when the log cannot be read.
  late final Set<(String, String)>? _taught = _readLog();

  final Map<String, Map<String, Set<String>>?> _cards = {};

  /// Each unit's state, in the order of [curriculum].
  List<Theory> theory(Curriculum curriculum) => [
    for (final unit in curriculum.units)
      if (unit.subject.isEmpty) Theory.none else _stateOf(unit),
  ];

  Theory _stateOf(Unit unit) {
    final counts = modules(unit.subject, unit.modules);
    if (counts == null) return Theory.unknown;
    return counts.values.every(
          (seen) => seen.live > 0 && seen.taught == seen.live,
        )
        ? Theory.done
        : Theory.pending;
  }

  /// How many live cards each of [modules] has and how many of them are
  /// taught. Null (logged) when that cannot be read, which is not "no cards".
  Map<String, ({int taught, int live})>? modules(
    String subject,
    Iterable<String> modules,
  ) {
    final taught = _taught;
    if (taught == null) return null;
    final cards = _cards.putIfAbsent(subject, () => _readCards(subject));
    if (cards == null) return null;
    return {
      for (final module in modules)
        module: (
          taught: (cards[module] ?? const {})
              .where((card) => taught.contains((subject, card)))
              .length,
          live: cards[module]?.length ?? 0,
        ),
    };
  }

  Set<(String, String)>? _readLog() {
    final bytes = tutor.readBytes('log.jsonl');
    if (bytes == null) return null;
    final taught = <(String, String)>{};
    for (final event in _events(bytes)) {
      if (event case {
        'k': 'taught',
        's': final String s,
        'c': final String c,
      }) {
        taught.add((s, c));
      } else if (event case {
        'k': 'untaught',
        's': final String s,
        'c': final String c,
      }) {
        taught.remove((s, c));
      }
    }
    return taught;
  }

  /// The lines of the log. The tutor writes it while this reads, so a line may
  /// be cut, even inside a letter. That costs this line only.
  List<Object?> _events(Uint8List bytes) {
    final events = <Object?>[];
    var bad = 0;
    for (var start = 0; start < bytes.length;) {
      final found = bytes.indexOf(0x0a, start);
      final end = found < 0 ? bytes.length : found;
      final line = Uint8List.sublistView(bytes, start, end);
      start = end + 1;
      try {
        final text = utf8.decode(line);
        if (text.trim().isNotEmpty) events.add(jsonDecode(text));
      } on FormatException {
        bad++;
      }
    }
    if (bad > 0) guardLog('$bad cut lines in the tutor log skipped');
    return events;
  }

  /// The live cards of each module of [subject].
  Map<String, Set<String>>? _readCards(String subject) {
    final name = 'subjects/$subject/cards.json';
    final json = tutor.readJson(name);
    if (json is! Map<String, Object?>) {
      guardLog('tutor file $name holds no cards');
      return null;
    }
    final cards = <String, Set<String>>{};
    for (final MapEntry(key: card, value: row) in json.entries) {
      if (row case {'module': final String module}) {
        if (row['suspended'] != true) (cards[module] ??= {}).add(card);
      } else {
        guardLog('tutor file $name: $card has no module');
        return null;
      }
    }
    return cards;
  }
}
