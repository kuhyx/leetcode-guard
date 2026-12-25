/// The signed `theory_phase.json`, which tells the tutor what it may teach
/// (`_phase_file.py`).
///
/// The tutor teaches nothing without a good file, so one that cannot be signed
/// is not written and the old one stays. It is also the guard's own memory:
/// when the inputs cannot be read, the last signed phase holds.
///
/// `theory_since` says when the unit's theory began. Minutes from before pay
/// nothing: else a subject the tutor does not hold back could be learned in
/// the morning and paid when its unit starts.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Seconds since 1970, as Python's `timestamp()`.
double epochSeconds(DateTime time) => time.microsecondsSinceEpoch / 1e6;

/// The file in [path], signed with [key].
class PhaseFile {
  /// The file; it need not be there.
  const new(this.path, this.key);

  /// Where it is.
  final String path;

  /// The shared key.
  final HmacKey? key;

  /// What the file says, when its signature fits.
  Map<String, Object?>? _stored() {
    final row = readJsonObject(path);
    if (row == null) return null;
    final detail = row['detail'];
    if (detail is Map<String, Object?> && (key?.verify(row) ?? false)) {
      return detail;
    }
    guardLog('phase file $path fails its signature, ignored');
    return null;
  }

  /// When the stored theory began; a file from before that was written down
  /// has only `at`.
  static double? _began(Map<String, Object?> stored) {
    for (final name in ['theory_since', 'at']) {
      if (stored[name] case final num at) return at.toDouble();
    }
    return null;
  }

  /// When [state]'s theory began. Null when the file says another unit or
  /// phase, or cannot be trusted: then nothing pays.
  double? since(PhaseState state) {
    final stored = _stored();
    return stored != null &&
            stored['unit'] == state.unit &&
            stored['phase'] == state.phase.name
        ? _began(stored)
        : null;
  }

  /// Writes [state] when it says something new, and answers whether it did.
  bool write(PhaseState state, {required Day day, required DateTime now}) {
    final content = {
      'unit': state.unit,
      'phase': state.phase.name,
      'teachable': [
        for (final (subject, module) in state.teachable) [subject, module],
      ],
    };
    final stored = _stored();
    if (stored != null &&
        content.keys.every(
          (name) => canonicalJson(stored[name]) == canonicalJson(content[name]),
        )) {
      return false;
    }
    final key = this.key;
    if (key == null) {
      guardLog('HMAC key unreadable: $path not rewritten');
      return false;
    }
    final at = epochSeconds(now);
    // Going on to the problems, or to other modules of the same unit, keeps
    // the start; coming back from the problems is a new one.
    final goesOn =
        stored != null &&
        stored['unit'] == state.unit &&
        (stored['phase'] == Phase.theory.name ||
            (stored['phase'] == Phase.solve.name &&
                state.phase == Phase.solve));
    final row = <String, Object?>{
      'kind': 'theory_phase',
      'entry_id': 'phase',
      'day': day.key,
      'detail': {
        ...content,
        'at': at,
        'theory_since': goesOn ? _began(stored) ?? at : at,
      },
    };
    try {
      writeAtomically(path, plainJson({...row, 'hmac': key.sign(row)}));
    } on FileSystemException catch (error) {
      guardLog('cannot write $path: $error');
      return false;
    }
    return true;
  }

  /// The last signed phase; null when there is none to trust.
  PhaseState? read() {
    final stored = _stored();
    if (stored == null) return null;
    final phase = Phase.values.asNameMap()[stored['phase']];
    final teachable = stored['teachable'];
    final pairs = [
      if (teachable is List)
        for (final pair in teachable)
          if (pair case [final String subject, final String module])
            (subject, module)
          else
            null,
    ];
    if (stored['unit'] case final String unit
        when phase != null && !pairs.contains(null)) {
      return PhaseState(
        unit: unit,
        phase: phase,
        subject: pairs.firstOrNull?.$1 ?? '',
        modules: [for (final pair in pairs) pair!.$2],
      );
    }
    guardLog('phase file $path has a bad shape, ignored');
    return null;
  }
}
