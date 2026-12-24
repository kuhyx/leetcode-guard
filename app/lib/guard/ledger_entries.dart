/// Makes each kind of ledger entry, signed (`_ledger_entries.py`).
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/submission.dart';

/// Signs entries of one moment with one key.
class EntryMaker {
  /// Entries written [now] and signed with [key].
  const new({required this.now, required this.key});

  /// When they are written.
  final DateTime now;

  /// What they are signed with; null leaves them unsigned.
  final HmacKey? key;

  LedgerEntry _entry(
    String id,
    String kind,
    Day day,
    Map<String, String> detail, {
    int amount = 0,
  }) => LedgerEntry(
    id: id,
    kind: kind,
    day: day.key,
    createdAt: isoLocal(now),
    amount: amount,
    detail: detail,
  ).sign(key);

  /// One credit for one accepted [solve].
  LedgerEntry credit(AcSubmission solve, Day day) =>
      _entry('ac:${solve.id}', Kind.credit, day, {
        'title_slug': solve.slug,
        'lang': solve.lang,
        'source': Source.leetcode,
        'submitted_at': '${solve.timestamp}',
      }, amount: 1);

  /// A [solve] from before the gate: worth nothing, and never a credit later,
  /// as it takes that credit's id.
  LedgerEntry seen(AcSubmission solve, Day day) => _entry(
    'ac:${solve.id}',
    Kind.seen,
    day,
    {'title_slug': solve.slug, 'source': Source.seed},
  );

  /// That the old solves were noted, [seeded] of them. The first run looks
  /// for this and not for a missing file: an empty ledger must be seeded too.
  LedgerEntry bootstrap(Day day, {required int seeded}) => _entry(
    'bootstrap:${day.key}',
    Kind.bootstrap,
    day,
    {'seeded': '$seeded', 'source': Source.seed},
  );

  /// One credit for time with the tutor; [detail] says what for.
  LedgerEntry theory(String id, Day day, Map<String, String> detail) => _entry(
    id,
    Kind.credit,
    day,
    {'source': Source.theory, ...detail},
    amount: 1,
  );

  /// What [day] took. [source] says how it was settled; the escape hatch and
  /// an outage charge too, and may push the balance below zero. The debt's
  /// [surcharge] is part of the amount, and named for a human reader.
  LedgerEntry charge(
    Day day, {
    String source = Source.leetcode,
    int surcharge = 0,
  }) => _entry('charge:${day.key}', Kind.charge, day, {
    'source': source,
    if (surcharge != 0) 'surcharge': '$surcharge',
  }, amount: dayCost(day) + surcharge);

  /// "[done] of [target]" for [day], which earned_time reads: both numbers
  /// are in the id. Worth nothing here.
  LedgerEntry progress(Day day, {required int done, required int target}) =>
      _entry('progress:${day.key}:$done:$target', Kind.progress, day, {
        'source': Source.leetcode,
        'for_day': day.key,
        'done': '$done',
        'target': '$target',
      });
}
