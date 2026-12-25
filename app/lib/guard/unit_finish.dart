/// The signed `unit_finish.json`, which starts the tutor's post-mortem
/// (`_unit_finish.py`).
///
/// A row for each finished unit with the problems solved in it, and a new one
/// whenever those change. The tutor decides what to do with it. Nothing here
/// pays or costs: without the file the same rows are written again.
library;

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

/// Writes the rows of one moment.
class UnitFinish {
  /// The solves in [ledger] of the units in [curriculum].
  const new({
    required this.ledger,
    required this.curriculum,
    required this.pool,
    required this.files,
    required this.key,
    required this.now,
  });

  /// Has the solves.
  final Ledger ledger;

  /// The units.
  final Curriculum curriculum;

  /// The problem list; it must be verified to be of use.
  final ProblemPool? pool;

  /// Where the files are.
  final GuardFiles files;

  /// The shared key.
  final HmacKey? key;

  /// When the rows are written.
  final DateTime now;

  /// Adds a row for each unit before [state]'s whose solves changed, and
  /// answers the new rows.
  List<Row> record(PhaseState state) {
    final units = curriculum.units;
    final current = units.indexWhere((unit) => unit.id == state.unit);
    if (current < 0 && state.unit.isNotEmpty) return const [];
    final finished = [
      for (final (index, unit) in units.indexed)
        if ((current < 0 || index < current) && unit.subject.isNotEmpty) index,
    ];
    if (finished.isEmpty) return const [];
    final solves = _solves();
    if (solves == null) return const [];
    final rows = _rows(files.unitFinish);
    final fresh = <Row>[];
    for (final index in finished) {
      final prefix = 'finish:${units[index].id}:';
      final mine = [
        for (final row in rows)
          if ('${row['entry_id']}'.startsWith(prefix)) row,
      ];
      if (mine.isNotEmpty && _says(mine.last, solves[index])) continue;
      final row = _row(
        'unit_finish',
        units[index],
        solves[index],
        mine.length + 1,
      );
      fresh.add(row);
    }
    if (fresh.isNotEmpty) _write(files.unitFinish, [...rows, ...fresh]);
    return fresh;
  }

  /// Writes the row for a trial post-mortem of the unit [id], finished or
  /// not. The same request keeps its row: the tutor starts a new trial for
  /// each new time in it. Null (logged) when there is none to write.
  Row? preview(String id) {
    final index = curriculum.units.indexWhere((unit) => unit.id == id);
    if (index < 0 || curriculum.units[index].subject.isEmpty) {
      guardLog('$id is not a unit with tutor theory');
      return null;
    }
    final solves = _solves();
    if (solves == null) return null;
    final kept = _rows(files.postmortemPreview).where(
      (row) => switch (row['detail']) {
        {'unit': final Object? unit} => unit == id,
        _ => false,
      },
    );
    if (kept.isNotEmpty && _says(kept.last, solves[index])) return kept.last;
    final row = _row('unit_preview', curriculum.units[index], solves[index], 1);
    _write(files.postmortemPreview, [row]);
    return row;
  }

  /// The solved problems of each unit, sorted; null without a signed list.
  List<List<String>>? _solves() {
    final pool = this.pool;
    if (pool == null || !pool.verified) {
      guardLog('no signed problem list: the solves of the units not written');
      return null;
    }
    final solved = ledger.trustedSolvedSlugs;
    final found = [for (final _ in curriculum.units) <String>{}];
    for (final problem in pool.problems) {
      if (!solved.contains(problem.slug)) continue;
      final index = curriculum.unitIndex(problem.topics);
      if (index < found.length) found[index].add(problem.slug);
    }
    return [for (final slugs in found) slugs.toList()..sort()];
  }

  static bool _says(Row row, List<String> solves) => switch (row['detail']) {
    {'solves': final Object? old} =>
      canonicalJson(old) == canonicalJson(solves),
    _ => false,
  };

  /// A signed row. Only a key finds the problem list good, so there is one.
  Row _row(String kind, Unit unit, List<String> solves, int number) {
    final row = <String, Object?>{
      'kind': kind,
      'entry_id': 'finish:${unit.id}:$number',
      'day': Day.local(now).key,
      'detail': {
        'unit': unit.id,
        'subject': unit.subject,
        'modules': unit.modules,
        'at': epochSeconds(now),
        'solves': solves,
      },
    };
    return {...row, 'hmac': key!.sign(row)};
  }

  /// The rows in [path] whose signature fits.
  List<Row> _rows(String path) {
    final rows = readJsonObject(path)?['entries'];
    if (rows is! List) return const [];
    final kept = [
      for (final row in rows)
        if (row is Row && (key?.verify(row) ?? false)) row,
    ];
    if (kept.length != rows.length) {
      guardLog('$path: ${rows.length - kept.length} unverified rows dropped');
    }
    return kept;
  }

  static void _write(String path, List<Row> rows) =>
      writeAtomically(path, plainJson({'version': 1, 'entries': rows}));
}
