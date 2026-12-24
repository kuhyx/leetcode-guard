/// The order topics are taught in, and which block a problem belongs to
/// (`_curriculum.py`).
library;

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// One theory block: the tags it claims and the tutor modules teaching them.
class Unit {
  /// A block; [subject] and [modules] are empty when no theory is mapped.
  const new({
    required this.id,
    required this.tags,
    this.subject = '',
    this.modules = const [],
    this.untagged = false,
  });

  /// Reads one row of the file; a [FormatException] says what is wrong.
  factory fromJson(Object? row) {
    if (row is! Map<String, Object?>) {
      throw FormatException('unit is not an object: $row');
    }
    final id = row['id'];
    if (id is! String || id.isEmpty) {
      throw FormatException('unit id must be a non-empty string: $id');
    }
    final tags = _strings(row['tags']);
    if (tags == null) {
      throw FormatException('unit $id: tags must be a list of strings');
    }
    final tutor = row.containsKey('tutor')
        ? row['tutor']
        : const <String, Object?>{};
    if (tutor is! Map<String, Object?>) {
      throw FormatException('unit $id: tutor must be an object');
    }
    final subject = tutor['subject'];
    final modules = _strings(tutor['modules']) ?? const [];
    final named =
        subject is String &&
        subject.isNotEmpty &&
        modules.isNotEmpty &&
        !modules.contains('');
    if (tutor.isNotEmpty && !named) {
      throw FormatException(
        'unit $id: tutor needs a subject and a list of modules',
      );
    }
    return Unit(
      id: id,
      tags: tags.toSet(),
      subject: named ? subject : '',
      modules: modules,
      untagged: row['untagged'] == true,
    );
  }

  static List<String>? _strings(Object? value) =>
      value is List && value.every((item) => item is String)
      ? value.cast<String>()
      : null;

  /// The block's name in the file, like `stack-queue`.
  final String id;

  /// LeetCode's tags this block claims.
  final Set<String> tags;

  /// The tutor's subject; empty when no theory is mapped.
  final String subject;

  /// The tutor's modules; the theory is done when all of them are.
  final List<String> modules;

  /// Whether problems without tags belong here (JavaScript, pandas).
  final bool untagged;
}

/// The blocks in teaching order, and the order that settles membership.
class Curriculum {
  /// The blocks; an empty [claimRank] means the teaching order.
  const new(this.units, {this.claimRank = const []});

  /// Reads the whole file; a [FormatException] says what is wrong.
  factory fromJson(Map<String, Object?> json) {
    final rows = json['units'];
    if (rows is! List || rows.isEmpty) throw const FormatException('no units');
    final units = [for (final row in rows) Unit.fromJson(row)];
    final ids = [for (final unit in units) unit.id];
    final tags = [
      for (final row in rows.cast<Map<String, Object?>>())
        ...row['tags']! as List,
    ];
    if (ids.toSet().length != ids.length ||
        tags.toSet().length != tags.length) {
      throw const FormatException('a unit id or a tag appears twice');
    }
    final order = json['claim_order'];
    if (order == null) return Curriculum(units);
    if (order is! List ||
        order.length != ids.length ||
        !order.toSet().containsAll(ids)) {
      throw const FormatException(
        'claim_order must list every unit id exactly once',
      );
    }
    return Curriculum(
      units,
      claimRank: [for (final id in ids) order.indexOf(id)],
    );
  }

  /// The curriculum in [path]. Null when there is no such file, and, with a
  /// line in the log, when it cannot be read.
  static Curriculum? load(String path) {
    final json = readJsonObject(path);
    if (json == null) return null;
    try {
      return Curriculum.fromJson(json);
    } on FormatException catch (error) {
      guardLog(
        'curriculum refused, keeping the acceptance order: ${error.message}',
      );
      return null;
    }
  }

  /// The blocks, in the order they are taught.
  final List<Unit> units;

  /// Each block's place when two claim one problem. Apart from the teaching
  /// order, so that teaching something earlier moves no problem elsewhere.
  final List<int> claimRank;

  int _rank(int index) => claimRank.isEmpty ? index : claimRank[index];

  /// The place, in teaching order, of the block a problem with these [topics]
  /// is in: the last to claim one of them, or `units.length` when none does.
  int unitIndex(Iterable<String> topics) {
    if (topics.isEmpty) {
      final index = units.indexWhere((unit) => unit.untagged);
      return index < 0 ? units.length : index;
    }
    var best = units.length;
    for (final (index, unit) in units.indexed) {
      if (topics.any(unit.tags.contains) &&
          (best == units.length || _rank(index) > _rank(best))) {
        best = index;
      }
    }
    return best;
  }
}

/// Whether the tutor has taught a block's theory.
enum Theory {
  /// No tutor module is mapped to the block: nothing to wait for.
  none,

  /// Every module is done.
  done,

  /// Some module is not done.
  pending,

  /// The tutor's files could not be read. Shown as pending, never as done.
  unknown;

  /// Whether the block's problems are marked and pushed down.
  bool get waits => this == pending || this == unknown;
}

/// The curriculum with each block's theory state, at one moment.
class Blocks {
  /// One state in [theory] per block, in the same order.
  const new(this.curriculum, this.theory);

  /// The blocks.
  final Curriculum curriculum;

  /// Their states.
  final List<Theory> theory;

  /// The state of the block a problem with these [topics] is in.
  Theory theoryOf(Iterable<String> topics) {
    final index = curriculum.unitIndex(topics);
    return index < theory.length ? theory[index] : Theory.none;
  }

  /// That block's name; empty when no block claims the problem.
  String unitId(Iterable<String> topics) {
    final index = curriculum.unitIndex(topics);
    final units = curriculum.units;
    return index < units.length ? units[index].id : '';
  }

  /// What the suggestions are sorted by between difficulty and acceptance:
  /// taught blocks first, then the waiting ones, each in teaching order.
  (int, int) key(Iterable<String> topics) =>
      (theoryOf(topics).waits ? 1 : 0, curriculum.unitIndex(topics));
}
