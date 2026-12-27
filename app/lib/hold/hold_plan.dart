/// Which i3 commands put the exercise screen right again.
///
/// Pure: a scene goes in, commands come out, and a scene that is right gives
/// none. The loop in `exercise_hold.dart` looks again after every event, so
/// one answer need not finish the job; what is still wrong shows next time.
///
/// The traps behind these rules are measured in `DOCS-unclosable-screen.md`.
library;

import 'package:leetcode_guard/hold/i3_scene.dart';
import 'package:leetcode_guard/hold/search_tab.dart';

/// The binding mode in the i3 config; it holds only `nop` keys.
const kHoldMode = 'exercise';

/// The workspace the exercise screen lives on.
const kHoldWorkspace = 'exercise';

/// Where windows that do not belong wait until the exercise is over.
const kAsideWorkspace = 'held';

/// The mark that brings the coach next to the page.
const _kPageMark = '_exercise_page';

/// A LeetCode page: "Print in Order - LeetCode" plus at most the browser's own
/// name, or the bare address a tab shows while it loads. The same rule as
/// `focus_sight.dart`, so the screen never holds a page the lock counts as
/// away.
final _exerciseTitle = RegExp(
  r'^leetcode\.com/|\S - LeetCode(?: [-\u2014] [^-\u2014]+)?$',
);

/// Whether [window] shows a LeetCode page.
bool isExercise(I3Window window) => _exerciseTitle.hasMatch(window.title);

/// The commands that turn [scene] into the held screen.
///
/// [page] and [coach] are container ids, null while they are not there. With
/// no page yet, unknown windows stay: a browser names its window late, and
/// the page must not be sent away for that.
///
/// [page] is the tab in front: LeetCode or the extra one. [behind] is the
/// other of the two; it waits aside, and coming to the front swaps them, so
/// the new one lands in the same place next to Claude.
List<String> holdSteps(I3Scene scene, {int? page, int? coach, int? behind}) {
  final pageWindow = scene.window(page);
  final coachWindow = scene.window(coach);
  final behindWindow = scene.window(behind);
  final ours = [?pageWindow, ?coachWindow];
  if (pageWindow != null && behindWindow?.workspace == kHoldWorkspace) {
    return [
      '[con_id=$page] swap container with con_id $behind',
      if (pageWindow.workspace == kHoldWorkspace)
        '[con_id=$behind] move container to workspace $kAsideWorkspace',
      '[con_id=$page] focus',
    ];
  }
  final moves = [
    if (pageWindow != null)
      for (final window in scene.windows)
        if (window.workspace == kHoldWorkspace &&
            !ours.contains(window) &&
            !_isPopup(window, pageWindow))
          '[con_id=${window.id}] move container to workspace $kAsideWorkspace',
    if (ours.any((window) => window.workspace != kHoldWorkspace)) ...[
      ..._uncover(scene),
      for (final window in ours)
        if (window.workspace != kHoldWorkspace)
          '[con_id=${window.id}] move container to workspace $kHoldWorkspace',
    ],
  ];
  return [
    if (scene.mode != kHoldMode) 'mode "$kHoldMode"',
    ...moves,
    if (scene.workspace != kHoldWorkspace)
      'workspace --no-auto-back-and-forth $kHoldWorkspace',
    // A move changes the layout, so the layout waits for the next look.
    if (moves.isEmpty) ..._layout(scene, pageWindow, coachWindow),
  ];
}

/// The commands that give the PC back. The page stays open as a plain window,
/// in sight also when the extra tab was in front of it.
///
/// The workspace gets a plain number, last, as the page still moves to it by
/// name. Left as `exercise` it looked like a hold that was on, and
/// session-resume opened the tutor on it again after a reboot (2026-12-27).
List<String> releaseSteps(I3Scene scene, {int? page}) => [
  'mode "default"',
  ..._uncover(scene),
  if (scene.window(page)?.workspace == kAsideWorkspace)
    '[con_id=$page] move container to workspace $kHoldWorkspace',
  if (scene.workspaces.contains(kHoldWorkspace))
    'rename workspace "$kHoldWorkspace" to "${_freeNumber(scene.workspaces)}"',
];

/// The lowest workspace number not in use. `2: web` uses 2, as in i3.
int _freeNumber(List<String> names) {
  final used = {
    for (final name in names)
      ?int.tryParse(RegExp(r'^\d+').stringMatch(name) ?? ''),
  };
  var number = 1;
  while (used.contains(number)) {
    number++;
  }
  return number;
}

/// Ends every fullscreen on the held workspace. i3 lets no window in while one
/// there has the keyboard, and answers "success" all the same.
List<String> _uncover(I3Scene scene) => [
  for (final id in {
    for (final window in scene.windows)
      if (window.workspace == kHoldWorkspace) ?window.covered,
  })
    '[con_id=$id] fullscreen disable',
];

bool _isPopup(I3Window window, I3Window page) =>
    window.role == 'pop-up' && window.wmClass == page.wmClass;

List<String> _layout(I3Scene scene, I3Window? page, I3Window? coach) {
  final main = page ?? coach;
  if (main == null) return const [];
  if (page != null && coach != null) {
    if (page.parent != coach.parent) {
      return [
        '[con_id=${page.id}] mark --replace $_kPageMark',
        '[con_id=${coach.id}] move container to mark $_kPageMark',
      ];
    }
    if (page.parentIsWorkspace) {
      // Wraps both in one container, which can go fullscreen. i3 does not
      // focus the parent of a fullscreen window, so that ends first.
      return [
        for (final id in {?page.covered, ?coach.covered})
          '[con_id=$id] fullscreen disable',
        '[con_id=${page.id}] focus',
        'focus parent',
        'split vertical',
      ];
    }
    // One of the two alone in fullscreen hides the other.
    if (page.covered != page.parent) {
      return [
        '[con_id=${page.parent}] fullscreen enable',
        '[con_id=${coach.id}] resize set 35 ppt',
        '[con_id=${page.id}] focus',
      ];
    }
    // A page that opened again lands to the right of Claude.
    if (scene.windows.indexOf(page) > scene.windows.indexOf(coach)) {
      return [
        '[con_id=${page.id}] swap container with con_id ${coach.id}',
        '[con_id=${coach.id}] resize set 35 ppt',
      ];
    }
  } else if (main.covered == null) {
    return [
      '[con_id=${main.id}] fullscreen enable',
      '[con_id=${main.id}] focus',
    ];
  }
  // Another site in the page gets the keyboard, or it could run beside a
  // focused Claude, which the lock does not count as time away.
  final strayed =
      page != null && page.wmClass != kSearchClass && !isExercise(page);
  final focusIsFine = scene.windows.any(
    (window) =>
        window.focused &&
        window.workspace == kHoldWorkspace &&
        !(strayed && window.id == coach?.id),
  );
  return [if (!focusIsFine) '[con_id=${main.id}] focus'];
}
