/// Where the guard's files are, and those of its neighbours it only reads
/// (other constants stand where they are used).
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';

/// A JSON object.
typedef Json = Map<String, Object?>;

/// The paths under one home folder.
class GuardFiles {
  /// The files under [home]; [focusFolder] replaces the focus project's.
  const new(this.home, {this.focusFolder});

  /// The files of the user this runs as.
  factory real([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    return GuardFiles(env['HOME']!, focusFolder: env['FOCUS_PROJECT_DATA']);
  }

  /// The user's home folder.
  final String home;

  /// The focus project's own folder, when it is not under [home].
  final String? focusFolder;

  String get _share => '$home/.local/share';

  /// The credits and charges.
  String get ledger => data('ledger.json');

  /// The signed difficulty of each problem.
  String get difficulty => data('difficulty.json');

  /// The problem pool, as last fetched.
  String get pool => data('pool_cache.json');

  /// Which unit is current, signed for the tutor.
  String get phase => data('theory_phase.json');

  /// Which units are finished, signed for the tutor.
  String get unitFinish => data('unit_finish.json');

  /// One unit, signed so that the tutor tries its post-mortem.
  String get postmortemPreview => data('postmortem_dry_run.json');

  /// The file [name] in the guard's own data folder.
  String data(String name) => '$_share/leetcode_guard/$name';

  /// The file [name] in the guard's configuration folder.
  String config(String name) => '$home/.config/leetcode_guard/$name';

  /// The file [name] of wake-alarm, which the guard only reads.
  String wakeAlarm(String name) => '$home/.local/state/wake_alarm/$name';

  /// The coach's written sessions.
  String get coachSessions => '$_share/leetcode-coach/sessions';

  /// The tutor's own folder.
  String get tutor => '$_share/tutor';

  /// The free days all lockers share.
  String get freeDays => '$_share/freedays/free_days.json';

  /// The sick days all lockers share.
  String get sickDays => '$_share/sickdays/sick_days.json';

  /// The focus projects.
  String get focusProjects =>
      '${focusFolder ?? '$_share/focus_project'}/projects.json';

  /// The ticked steps of each problem. Display-only.
  String get solveSteps => data('solve_steps.json');

  /// What wake-alarm signs after a missed alarm.
  String get workdayPenalty => wakeAlarm('workday_penalty.json');
}

/// The JSON object in [path]. Null when there is no such
/// file, and, with a line in the log, when it is no JSON object.
Json? readJsonObject(String path) {
  final file = File(path);
  if (!file.existsSync()) return null;
  try {
    final read = jsonDecode(file.readAsStringSync());
    if (read is Json) return read;
    guardLog('$path holds no JSON object');
  } on Exception catch (error) {
    guardLog('cannot read $path: $error');
  }
  return null;
}
