/// Prints what the Dart theory rules make of copies of the real files, one
/// JSON line per copy: `scripts/dart_parity_live.py` holds it against Python.
/// Each argument is `<home folder>=<microseconds since 1970>`. It polls for
/// real, so it must never be given the real home.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/theory.dart';
import 'package:leetcode_guard/guard/theory_poll.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_held.dart';

void main(List<String> looks) {
  final key = HmacKey.read();
  for (final look in looks) {
    final [home, micros] = look.split('=');
    if (home == Platform.environment['HOME']) throw ArgumentError(home);
    final now = DateTime.fromMicrosecondsSinceEpoch(int.parse(micros));
    stdout.writeln(jsonEncode(_answers(GuardFiles(home), key, now)));
  }
}

Map<String, Object?> _answers(GuardFiles home, HmacKey? key, DateTime now) {
  final day = Day.local(now);
  final ledger = Ledger.load(home.ledger, key);
  final units = Curriculum.load('../leetcode_guard/curriculum.json')!;
  final seen = pollTheory(
    ledger,
    files: home,
    key: key,
    curriculum: units,
    day: day,
    now: now,
  );
  final state = seen.state;
  final paid = theoryCredits(ledger, day);
  final tutor = TutorFiles(home.tutor, key);
  final cards = TutorCards(tutor);
  final taught = units.units.where((unit) => unit.subject.isNotEmpty);
  final reviews = ReviewWatch(tutor);
  return {
    'day': day.key,
    'state': state == null
        ? null
        : [
            state.unit,
            state.phase.name,
            state.subject,
            state.modules,
            state.solved,
            state.total,
            state.doneAt,
          ],
    'minutes': seen.minutes,
    'minted': [for (final entry in seen.minted) entry.id],
    'into': state == null
        ? null
        : minutesIntoCredit(ledger, state, seen.minutes, day: day),
    'credits': [paid.today, paid.total],
    'due': [
      for (final unit in taught)
        switch (reviews.read([
          for (final module in unit.modules) (unit.subject, module),
        ], now.millisecondsSinceEpoch)) {
          DueRead(:final status, :final count, :final target) => [
            status.name,
            count,
            [?target?.$1, ?target?.$2],
          ],
        },
    ],
    'theory': [for (final state in cards.theory(units)) state.name],
    'cards': [
      for (final unit in taught)
        cards
            .modules(unit.subject, unit.modules)
            ?.map((name, seen) => MapEntry(name, [seen.taught, seen.live])),
    ],
    'held': [
      for (final unit in taught) _held(Held.read(tutor, unit.subject), unit),
    ],
    'files': [
      for (final path in [home.ledger, home.phase, home.unitFinish])
        if (File(path).existsSync()) File(path).readAsStringSync() else null,
    ],
  };
}

Object? _held(Map<String, Held>? held, Unit unit) {
  if (held == null) return null;
  final counts = Held.counts(held, unit.modules);
  return [
    held.map((name, one) => MapEntry(name, [one.step.$1.name, one.step.$2])),
    [counts.unreviewed, counts.flagged],
  ];
}
