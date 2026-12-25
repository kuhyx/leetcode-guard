/// The problems that wait: the tutor's twins (`_twins.py`) and the shipped list
/// of delayed checks (`_delayed_checks.py`).
///
/// Both only decide which rows the list shows, so nothing here throws and a
/// broken file means none, with a line in the log.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

/// One pair: `keep` is practised, `hold` stays off the list until that aged.
typedef Twin = ({String keep, String hold, String module});

/// Every twin pair of every subject's `coverage.json` under [root]. A subject
/// without the file has none, and says nothing: most have none.
List<Twin> readTwins(Iterable<String> subjects, String root) {
  final tutor = TutorFiles(root, null);
  final found = <Twin>[];
  for (final subject in subjects.toSet()) {
    final name = 'subjects/$subject/coverage.json';
    final path = '$root/$name';
    if (FileStat.statSync(path).type == FileSystemEntityType.notFound) continue;
    final document = tutor.readJson(name);
    if (document == null) continue;
    if (document is! Map<String, Object?>) {
      guardLog('tutor coverage $path is not an object, no holds');
      continue;
    }
    for (final MapEntry(key: module, value: row) in document.entries) {
      if (row case {'twins': final List<Object?> pairs}) {
        for (final pair in pairs) {
          if (pair case {'keep': final String keep, 'hold': final String hold}
              when keep.isNotEmpty && hold.isNotEmpty) {
            found.add((keep: keep, hold: hold, module: module));
          } else {
            guardLog('twin in $path ($module) is malformed, skipped');
          }
        }
      }
    }
  }
  return found;
}

/// One unit's delayed checks: problems to solve again once the cards that were
/// repaired have been reviewed.
class DelayedChecks {
  /// Checks of [slugs], offered after every one of [gateCards].
  const new({
    required this.unit,
    required this.subject,
    required this.module,
    required this.slugs,
    required this.gateCards,
  });

  /// The curriculum unit.
  final String unit;

  /// The tutor's subject.
  final String subject;

  /// The tutor's module.
  final String module;

  /// The problems, at least one, none twice.
  final List<String> slugs;

  /// The ids of the edited cards, at least one, none twice.
  final List<String> gateCards;

  /// The checks in [document]; null, with a line in the log, when malformed.
  static DelayedChecks? parse(Object? document) {
    if (document is! Map<String, Object?>) {
      guardLog('delayed checks refused, offering none: not an object');
      return null;
    }
    try {
      return DelayedChecks(
        unit: _text(document, 'unit'),
        subject: _text(document, 'subject'),
        module: _text(document, 'module'),
        slugs: _strings(document, 'slugs'),
        gateCards: _strings(document, 'gate_cards'),
      );
    } on FormatException catch (error) {
      guardLog('delayed checks refused, offering none: ${error.message}');
      return null;
    }
  }

  /// The checks in the file [path]; null when there is none to be read.
  static DelayedChecks? load(String path) {
    final document = readJsonObject(path);
    return document == null ? null : parse(document);
  }

  static String _text(Map<String, Object?> document, String name) =>
      switch (document[name]) {
        final String value when value.isNotEmpty => value,
        _ => throw FormatException('$name must be a non-empty string'),
      };

  static List<String> _strings(Map<String, Object?> document, String name) {
    if (document[name] case final List<Object?> items when items.isNotEmpty) {
      final texts = [
        for (final item in items)
          if (item is String && item.isNotEmpty) item,
      ];
      if (texts.length == items.length &&
          texts.toSet().length == items.length) {
        return texts;
      }
    }
    throw FormatException('$name must be a non-empty list of distinct strings');
  }
}
