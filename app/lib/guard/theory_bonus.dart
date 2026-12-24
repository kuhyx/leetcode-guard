/// The credits for getting something done with the tutor, one each and on top
/// of the minutes (`_theory_finish.py`, `_theory_redone.py`,
/// `_review_clear.py`).
///
/// - A module done today, once for ever: its id has no day in it.
/// - A unit learned again after a post-mortem, once for each revision.
/// - Every due card of the current unit reviewed, once a day.
///
/// "Cannot check" pays nothing.
library;

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/theory_pool.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/tutor_minutes.dart';

/// The tutor's file of post-mortem revisions, in its folder.
const revisionsFile = 'postmortems/revisions.json';

/// A unit that a post-mortem sent back to its theory.
typedef Revision = ({
  String unit,
  String subject,
  List<String> modules,
  int number,
  double at,
});

/// The credits of one moment that [ledger] does not have yet.
class TheoryBonus {
  /// What is earned on [day] by the files of [tutor].
  const new({
    required this.ledger,
    required this.day,
    required this.maker,
    required this.tutor,
  });

  /// What was paid before.
  final Ledger ledger;

  /// The local day.
  final Day day;

  /// Signs the new credits.
  final EntryMaker maker;

  /// The tutor's files.
  final TutorFiles tutor;

  /// The modules done today of the unit [state] is in and of the one that was
  /// current [before] this run. Units that nobody was in never pay: the tutor
  /// writes rows for those too.
  List<LedgerEntry> finished(
    PhaseState state,
    PhaseState? before,
    Curriculum curriculum,
  ) {
    final wanted = [
      for (final module in state.modules) (state.unit, state.subject, module),
      if (before != null && before.unit.isNotEmpty && before.unit != state.unit)
        for (final unit in curriculum.units)
          if (unit.id == before.unit)
            for (final module in unit.modules) (unit.id, unit.subject, module),
    ];
    if (wanted.isEmpty) return const [];
    final rows = tutor.signedRows(TutorFiles.moduleState, strict: true);
    if (rows == null) return const [];
    final states = TutorFiles.moduleStates(rows);
    return [
      for (final (unit, subject, module) in wanted)
        if (states[(subject, module)] case ModuleState(done: true, :final row)
            when row['day'] == day.key &&
                !ledger.has('theory-done:$subject:$module'))
          maker.theory('theory-done:$subject:$module', day, {
            'unit': unit,
            'subject': subject,
            'module': module,
            'finish': '1',
          }),
    ];
  }

  /// The units learned again today, of those current now or [before].
  List<LedgerEntry> redone(PhaseState state, PhaseState? before) {
    final units = {state.unit, ?before?.unit}..remove('');
    String id(Revision found) =>
        'theory-redone:${found.subject}:${found.unit}:${found.number}';
    final wanted = {
      for (final found in _revisions())
        if (units.contains(found.unit) && !ledger.has(id(found)))
          id(found): found,
    };
    if (wanted.isEmpty) return const [];
    final rows = tutor.signedRows(TutorFiles.moduleState, strict: true);
    if (rows == null) return const [];
    return [
      for (final MapEntry(:key, value: found) in wanted.entries)
        if (found.modules.every((module) => _again(rows, found, module)))
          maker.theory(key, day, {
            'unit': found.unit,
            'subject': found.subject,
            'rev': '${found.number}',
            'redone': '1',
          }),
    ];
  }

  /// No file is no revision: so it is until the first post-mortem.
  List<Revision> _revisions() {
    if (!tutor.has(revisionsFile)) return const [];
    return [
      for (final row in tutor.signedRows(revisionsFile) ?? const <Row>[])
        if (row
            case {
              'kind': 'postmortem_rev',
              'detail': {
                'unit': final String unit,
                'subject': final String subject,
                'modules': final List<Object?> modules,
                'rev': final int number,
                'at': final num at,
              },
            }
            when modules.isNotEmpty)
          (
            unit: unit,
            subject: subject,
            modules: [for (final module in modules) '$module'],
            number: number,
            at: at.toDouble(),
          ),
    ];
  }

  /// Whether [module] was taken back after [found] and is done again today. A
  /// row that only says "done" once more is no second pass.
  bool _again(List<Row> rows, Revision found, String module) {
    double? undone;
    for (final row in rows) {
      final state = TutorFiles.stateOf(row, (found.subject, module));
      if (state != null && !state.done && state.at > found.at) {
        if (undone == null || state.at < undone) undone = state.at;
      }
    }
    final last = TutorFiles.moduleStates(rows)[(found.subject, module)];
    return undone != null &&
        last != null &&
        last.done &&
        last.at > undone &&
        '${last.row['day']}' == day.key;
  }

  /// The current unit's cards, when some were reviewed today and none is due.
  List<LedgerEntry> cleared(PhaseState state) {
    final id = 'review-clear:${day.key}:${state.unit}';
    if (state.phase == Phase.none || state.modules.isEmpty || ledger.has(id)) {
      return const [];
    }
    final targets = {
      for (final module in state.modules) (state.subject, module),
    };
    final minutes = tutor.signedRows(tutorLedgerFile);
    if (minutes == null || TutorMinutes(minutes, day).reviews(targets) == 0) {
      return const [];
    }
    final rows = tutor.signedRows(reviewDueFile, strict: true);
    if (rows == null) return const [];
    final latest = latestDue(rows);
    final now = maker.now.millisecondsSinceEpoch;
    var cards = 0;
    for (final target in targets) {
      final due = latest[target];
      if (due == null) {
        guardLog('review clear cannot be checked: no due row for $target');
        return const [];
      }
      // A row of another day would pay today for what was cleared then.
      if (localDay(due.at)?.key != day.key ||
          due.times.any((time) => time <= now)) {
        return const [];
      }
      cards += due.times.length;
    }
    return [
      maker.theory(id, day, {'unit': state.unit, 'cards': '$cards'}),
    ];
  }
}
