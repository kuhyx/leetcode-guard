/// The lock's window over a fake X server.
library;

import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/guard/view_phase.dart';
import 'package:leetcode_guard/guard/view_rows.dart';
import 'package:leetcode_guard/lock/lock_window.dart';

import '../guard/golden.dart';
import '../guard/home.dart';
import 'fake_screen.dart';

/// A window, its guard and what it called.
class WindowBench {
  /// A window, [real] or for a demo.
  new({bool real = true}) {
    window = LockWindow(
      screen: screen,
      guard: (onMonitors) {
        guard = GuardBench(real: real, onMonitors: onMonitors, over: screen);
        return guard.guard;
      },
      onClosed: () {
        if (stuck) throw StateError('turn');
        closed++;
      },
      now: () => goldenNow,
    );
  }

  /// The X server.
  final screen = FakeScreen();

  /// The hold.
  late final GuardBench guard;

  /// The window.
  late final LockWindow window;

  /// How often it said that it is closed.
  int closed = 0;

  /// Whether saying so fails.
  bool stuck = false;
}

/// The rules of the way out over an empty history.
EscapeTracker freshTracker() =>
    EscapeTracker(guardEscape, tempHome().data('escape.json'), goldenKey);

/// [count] problems.
List<ProblemLine> problemLines(int count) => [
  for (var i = 1; i <= count; i++)
    ProblemLine(
      label: 'P$i',
      url: 'url$i',
      slug: i == 2 ? '' : 'slug$i',
      mark: '◆',
      difficulty: const ['Easy', 'Medium', 'Hard', ''][i % 4],
    ),
];

/// What the lock shows.
ViewModel shown({
  int problems = 3,
  bool unlocked = false,
  bool showEscape = false,
  bool statusOk = true,
  List<String> notes = const [],
  PhaseScreen screen = const PhaseScreen(),
}) => ViewModel(
  headline: 'HEAD',
  balanceLine: 'BALANCE',
  statusLine: 'STATUS',
  notes: notes,
  problems: problemLines(problems),
  unlocked: unlocked,
  showEscape: showEscape,
  statusOk: statusOk,
  screen: screen,
);
