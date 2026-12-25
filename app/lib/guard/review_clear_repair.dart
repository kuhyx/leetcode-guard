/// The one-off repair of a review clear the live rule missed, and its command
/// (`_review_clear_repair.py`, `_review_clear_cli.py`).
///
/// It mints only on signed evidence: the tutor's review minutes of that day,
/// the day's charge, and due rows written after the day ended with every card
/// due after it. The live rule is `TheoryBonus.cleared`.
library;

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/theory_pool.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_minutes.dart';

/// The reported day.
final Day repairDay = Day(2026, 11, 24);

/// The unit that was current then.
const repairUnit = 'prefix-sums';

/// What one repair run did.
enum Repair {
  /// The credit was added.
  minted('minted'),

  /// It was there before.
  already('already minted'),

  /// Evidence is missing or cannot be checked.
  refused('refused');

  new(this.text);

  /// The words of the command's line.
  final String text;
}

String _id(Day day, String unit) => 'review-clear:${day.key}:$unit';

/// The card count of [targets] when every piece of evidence holds, else null.
int? _evidence(
  Ledger ledger,
  Day day,
  Set<ModuleKey> targets,
  TutorFiles tutor,
) {
  if (!ledger.has('charge:${day.key}')) {
    guardLog('repair: no charge:${day.key}');
    return null;
  }
  final minutes = tutor.signedRows(tutorLedgerFile);
  if (minutes == null || TutorMinutes(minutes, day).reviews(targets) == 0) {
    guardLog('repair: no signed review of $targets on ${day.key}');
    return null;
  }
  final rows = tutor.signedRows(reviewDueFile, strict: true);
  if (rows == null) return null;
  final latest = latestDue(rows);
  // Local midnight after the day, in milliseconds.
  final end = DateTime.parse(day.plus(1).key).millisecondsSinceEpoch;
  var cards = 0;
  for (final target in targets) {
    final due = latest[target];
    if (due == null) {
      guardLog('review clear cannot be checked: no due row for $target');
      return null;
    }
    if (due.at < end / 1000 || due.times.any((time) => time < end)) {
      guardLog('repair: a due row does not put every card after the day');
      return null;
    }
    cards += due.times.length;
  }
  return cards;
}

/// Mints `review-clear:<day>:<unit>` into [ledger] on signed evidence.
Repair repairReviewClear(
  Ledger ledger, {
  required Day day,
  required String unit,
  required Curriculum? curriculum,
  required EntryMaker maker,
  required TutorFiles tutor,
}) {
  final id = _id(day, unit);
  if (ledger.has(id)) return Repair.already;
  final found = (curriculum?.units ?? const <Unit>[])
      .where((row) => row.id == unit && row.modules.isNotEmpty)
      .firstOrNull;
  if (found == null) {
    guardLog('repair: unit $unit has no tutor modules');
    return Repair.refused;
  }
  final targets = {for (final module in found.modules) (found.subject, module)};
  final cards = _evidence(ledger, day, targets, tutor);
  if (cards == null) return Repair.refused;
  ledger.append([
    maker.theory(id, day, {'unit': unit, 'cards': '$cards', 'repair': 'true'}),
  ]);
  return Repair.minted;
}

/// `--repair-review-clear`: runs the repair on the live ledger of [files],
/// says what happened through [say] and gives the exit code, 1 when refused.
Future<int> cmdRepairReviewClear({
  required GuardFiles files,
  required Curriculum? curriculum,
  required DateTime now,
  required void Function(String line) say,
  String keyPath = defaultKeyPath,
  Day? day,
  String unit = repairUnit,
  Spawn spawn = spawnDetached,
}) async {
  final of = day ?? repairDay;
  final key = HmacKey.read(keyPath);
  final ledger = Ledger.load(files.ledger, key);
  final result = repairReviewClear(
    ledger,
    day: of,
    unit: unit,
    curriculum: curriculum,
    maker: EntryMaker(now: now, key: key),
    tutor: TutorFiles(files.tutor, key),
  );
  if (result == Repair.minted && ledger.save(files.ledger)) {
    await requestPush(files.ledger, files, spawn: spawn);
  }
  say('${result.text} ${_id(of, unit)}');
  return result == Repair.refused ? 1 : 0;
}
