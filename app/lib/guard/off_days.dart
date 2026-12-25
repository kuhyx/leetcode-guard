/// The days this gate stands down: free, sick, or taken by a focus project
/// (`_sick.py`, `_focus.py` and the packages they ask).
///
/// Every doubt means "the gate is on": a list that cannot be read has no days.
library;

import 'package:crdt_sync/crdt_sync.dart' show Record;
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// The lockers a sick day may keep on.
abstract final class Locker {
  /// This gate.
  static const leetcode = 'leetcode';

  /// The wake alarm.
  static const alarm = 'alarm';
}

/// The three lists, read once.
class OffDays {
  /// The lists as they are in [files] now.
  factory read(GuardFiles files) => OffDays._(
    _records(files.freeDays),
    _records(files.sickDays),
    _projects(files.focusProjects),
  );

  new _(this._free, this._sick, this._focus);

  final Map<String, Record> _free;
  final Map<String, Record> _sick;
  final List<_Project> _focus;

  /// Whether [day] is in the shared free-day list.
  bool isFree(Day day) => _state(_free[day.key]) == 'free';

  /// Whether [day] is sick and switches [locker] off: a sick day may keep
  /// some lockers on.
  bool isSick(Day day, String locker) {
    final record = _sick[day.key];
    return _state(record) == 'sick' && !_keeps(record!, locker);
  }

  /// Whether [day] is sick but keeps [locker] on.
  bool isSickKeeping(Day day, String locker) {
    final record = _sick[day.key];
    return _state(record) == 'sick' && _keeps(record!, locker);
  }

  /// The focus project that takes this gate's place on [day].
  String? focusProject(Day day) {
    final active = _focus.where((project) => project.covers(day)).toList();
    if (active.length > 1) {
      guardLog('focus projects overlap on ${day.key}: the gate stays on');
      return null;
    }
    return active.isNotEmpty && active.single.replaces(day)
        ? active.single.name
        : null;
  }

  /// Whether this gate is off for sickness or a focus project; such a day
  /// costs nothing and is never owed.
  bool standsDown(Day day) =>
      isSick(day, Locker.leetcode) || focusProject(day) != null;

  /// A shared list, by day. One record that is none spoils the whole list.
  static Map<String, Record> _records(String path) {
    final json = readJsonObject(path) ?? const {};
    try {
      return {
        for (final MapEntry(:key, :value) in json.entries)
          key: Record.fromJson(value! as Map<String, dynamic>),
      };
    } on Object catch (error) {
      guardLog('$path has a bad record, taken as empty: $error');
      return const {};
    }
  }

  static Object? _state(Record? record) =>
      record == null || record.deleted ? null : record.fields['state']?.$1;

  /// Whether the sick day [record] keeps [locker] on. A keep list older than
  /// the state belongs to an earlier sick day, and keeps nothing; one that is
  /// no list of names keeps every locker on.
  static bool _keeps(Record record, String locker) {
    final keep = record.fields['keep'];
    if (keep == null || keep.$2 < record.fields['state']!.$2) return false;
    final lockers = keep.$1;
    if (lockers is List && lockers.every((item) => item is String)) {
      return lockers.contains(locker);
    }
    guardLog('sick day ${record.id} has a bad keep list: every locker is on');
    return true;
  }

  static List<_Project> _projects(String path) {
    final rows = readJsonObject(path)?['projects'] ?? const <Object?>[];
    final read = [if (rows is List) ...rows.map(_Project.of) else null];
    if (read.contains(null)) {
      guardLog('$path has a bad project: the gate stays on');
      return const [];
    }
    return read.nonNulls.toList();
  }
}

/// A focus project, as far as this gate needs it.
class _Project {
  new(this.name, this._start, this._last, this._gates, this._history);

  static _Project? of(Object? row) {
    if (row case {
      'id': _,
      'daily_minutes': num _,
      'unlock_minutes': num _,
      'name': final String name,
      'start': final String start,
      'end': final String end,
      'replaces': final List<Object?> gates,
    }) {
      final ended = row['ended_on'];
      final first = Day.parse(start);
      final last = Day.parse(ended is String && ended != '' ? ended : end);
      final past = [
        if (row['history'] case final List<Object?> rows)
          for (final row in rows) _limits(row),
      ];
      if (first != null && last != null && !past.contains(null)) {
        return _Project(name, first, last, gates, past.nonNulls.toList());
      }
    }
    return null;
  }

  static (Day, List<Object?>?)? _limits(Object? row) {
    if (row case {'until': final String until}) {
      final gates = row['replaces'];
      final day = Day.parse(until);
      if (day != null) return (day, gates is List ? gates : null);
    }
    return null;
  }

  final String name;
  final Day _start;
  final Day _last;
  final List<Object?> _gates;

  /// Earlier settings, oldest first, each with its last day.
  final List<(Day, List<Object?>?)> _history;

  bool covers(Day day) => !(day < _start) && !(_last < day);

  bool replaces(Day day) {
    for (final (until, gates) in _history) {
      if (!(until < day)) return (gates ?? _gates).contains(Locker.leetcode);
    }
    return _gates.contains(Locker.leetcode);
  }
}
