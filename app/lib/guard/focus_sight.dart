/// Is the exercise the window the user works in (`_focus_sight.py`). "Cannot
/// check" is never "away".
library;

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/hold/i3_scene.dart';

/// What the last look found.
enum Sight {
  /// The exercise is focused.
  onTask,

  /// Something else, or nothing, is focused.
  away,

  /// Claude or the extra tab, on the held exercise screen.
  beside,

  /// Cannot check.
  unknown,

  /// Another lock is up.
  otherLock,
}

const _tutorClass = 'tutor'; // tutor/run.sh: --class=tutor
// app/lib/hold: hold_commands.dart, search_tab.dart
const _besideClasses = {'leetcode-coach', 'leetcode-search'};

// A LeetCode page plus at most the browser's own name, so a video called
// "... - LeetCode - YouTube" is not one; or the bare address of a loading tab.
final _exerciseTitle = RegExp(
  r'^leetcode\.com/|\S - LeetCode(?: [-\u2014] [^-\u2014]+)?$',
);

/// Whether a window with this class and title is the exercise.
bool isExercise(String wmClass, String title) =>
    wmClass == _tutorClass || _exerciseTitle.hasMatch(title);

/// What [scene] has focused. No focused window (the page was closed) is away.
///
/// Only with the screen [held] are Claude and the extra tab part of the
/// exercise.
Sight sightOf(I3Scene scene, {bool held = false}) {
  final window = scene.windows.where((window) => window.focused).firstOrNull;
  if (window == null) return Sight.away;
  if (isExercise(window.wmClass, window.title)) return Sight.onTask;
  if (held && _besideClasses.contains(window.wmClass)) return Sight.beside;
  return Sight.away;
}

/// Looks at the focus through i3.
class FocusSight {
  /// [scene] is `I3Client.scene`, without `I3SOCK` in its environment;
  /// [otherLock] says whether a stronger lock owns the screen.
  const new({required this.scene, required this.otherLock, required this.held});

  /// Reads the windows.
  final Future<I3Scene> Function() scene;

  /// Whether a stronger lock is up.
  final bool Function() otherLock;

  /// Whether the exercise is held on the screen.
  final bool Function() held;

  /// One look.
  Future<Sight> look() async {
    try {
      if (otherLock()) return Sight.otherLock;
      return sightOf(await scene(), held: held());
    } on Object catch (error) {
      guardLog('cannot check the focused window: $error');
      return Sight.unknown;
    }
  }
}
