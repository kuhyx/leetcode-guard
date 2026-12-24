/// One window of the held screen: started, found, and started again when gone.
library;

import 'package:leetcode_guard/hold/i3_scene.dart';

/// Starts one of the programs and returns how to end it.
typedef Launch = Future<void Function()> Function();

/// One of the windows: whether it is there, and when it was last started.
class HoldSlot {
  /// Waits for the window of [launch].
  new(
    this.launch, {
    required this.fits,
    required this.patience,
    required this.tries,
    this.quickEnd = Duration.zero,
    this.shared = false,
    this.adopt = false,
  });

  /// Starts the program.
  final Launch launch;

  /// Whether a window is the one this slot waits for.
  final bool Function(I3Window) fits;

  /// How long a start may take before it counts as failed.
  final Duration patience;

  /// How many starts in a row may fail.
  final int tries;

  /// A window gone sooner than this counts as a failed start. Zero for the
  /// page: closing it twice in a row must not end the hold.
  final Duration quickEnd;

  /// Whether a window from before the hold may be the one. The tutor hands its
  /// route to the window that is already open, and the new one closes itself.
  final bool shared;

  /// Whether such a window will do as it is, without a start. For the tutor's
  /// home page: a start with that route would open a second window.
  final bool adopt;

  /// The window, once it is there.
  int? id;

  /// When the program was last started; null: never, or its window is gone.
  Duration? started;

  /// Ends the program that was started last.
  void Function()? end;

  int _failed = 0;
  Duration _found = Duration.zero;

  /// Whether [tries] starts in a row have failed.
  bool get givenUp => _failed >= tries;

  /// Forgets a failed start, so the next one is a first one again.
  void rest() {
    _failed = 0;
    started = null;
  }

  /// Starts the program again when it is due.
  Future<void> tend(Duration now) async {
    if (id != null || givenUp) return;
    final since = started;
    if (since != null && now - since < patience) return;
    if (since != null) _failed++;
    if (givenUp) return;
    started = now;
    end = await launch();
  }

  /// Follows the window: gone means due again, found means it worked.
  void follow(I3Scene scene, Duration now, Set<int> before) {
    // Before the start, a window that fits has not been given the route yet.
    if ((started == null && !adopt) || scene.window(id) != null) return;
    final lost = id != null;
    id = _find(scene, before);
    if (id != null) {
      _found = now;
    } else if (lost) {
      _failed = now - _found < quickEnd ? _failed + 1 : 0;
      started = null;
    }
  }

  int? _find(I3Scene scene, Set<int> before) => scene.windows
      .where((it) => fits(it) && (shared || !before.contains(it.id)))
      .firstOrNull
      ?.id;
}
