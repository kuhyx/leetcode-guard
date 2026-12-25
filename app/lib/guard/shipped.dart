/// The files that ship beside the programs, as `scripts/build_dart.sh` lays
/// them out: `cli`, `lock` and `hold` hold one program each, `share` the data.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';

/// One installed copy of the guard.
class Shipped {
  /// The copy in the folder [root].
  const new(this.root);

  /// The copy that [executable] is a part of.
  ///
  /// A copy without its data still gives a path: a lock that shows no list
  /// is better than no lock.
  factory around(String executable) {
    final own = File(executable).parent;
    for (var folder = own; ; folder = folder.parent) {
      final found = Shipped(folder.path);
      if (File(found.curriculum).existsSync()) return found;
      if (folder.parent.path == folder.path) break;
    }
    guardLog('no share/curriculum.json above $executable: broken install');
    return Shipped(own.parent.path);
  }

  /// The folder of this copy.
  final String root;

  /// The order of the units.
  String get curriculum => '$root/share/curriculum.json';

  /// The problems that come back after some days.
  String get checks => '$root/share/delayed_checks.json';

  /// The problems of the coach's clusters.
  String get clusters => '$root/share/clusters.json';

  /// The coach's data and texts (`SKILL.md`).
  String get coachFolder => '$root/share';

  /// The toolbox as it was built; see `toolboxFile`.
  String get toolbox => '$root/share/toolbox.json';

  /// The answers that the coach grades against.
  String get answerKey => '$root/share/answer_key.json';

  /// The folder of the sheets.
  String get skeletons => '$root/share/skeletons';

  /// The command line program.
  String get cli => '$root/cli/bin/leetcode_guard';

  /// The program that holds an exercise on the screen.
  String get hold => '$root/hold/bin/exercise_hold';

  /// The files that order the problems of the user of [files].
  OrderPaths paths(GuardFiles files) => (
    delayed: (
      checks: checks,
      curriculum: curriculum,
      tutor: files.tutor,
      seen: files.data('delayed_checks_seen.json'),
    ),
    phase: files.phase,
  );
}
