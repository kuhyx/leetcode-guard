/// Keeps the study strip up to date (`_lock_study.py`; the text is in
/// `strip_text.dart`).
library;

import 'package:leetcode_guard/guard/gate_progress.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/strip_text.dart';

/// How often the strip is looked at again.
const stripTick = Duration(seconds: 1);

/// The strip of one lock: shown in study mode, painted only on a change.
class StudyStrip {
  /// Shown through [host]'s screen.
  new(this.host);

  /// The lock.
  final LockHost host;

  ({int hollow, int? filled})? _counts;
  Object? _painted;
  bool _shown = false;
  int _run = 0;

  /// Puts the strip up.
  void show() {
    drop();
    _counts = null;
    _shown = true;
    _paint();
    _schedule(_run);
  }

  /// Paints again now; with [counts] when the poll has just read them.
  void refresh([({int hollow, int? filled})? counts]) {
    _counts = counts;
    if (_shown) _paint();
  }

  /// Takes the strip away.
  void drop() {
    _run++;
    if (!_shown) return;
    _shown = false;
    _painted = null;
    host.screen.strip(null);
  }

  void _schedule(int run) => host.deps.after(stripTick, () {
    if (run != _run) return;
    _paint();
    _schedule(run);
  });

  void _paint() {
    // Counted once per refresh, not per tick: it reads the ledger.
    final counts = _counts ??= stripCounts(
      host.ledger,
      host.decision(),
      files: host.deps.files,
      key: host.deps.key,
    );
    final text = StripText(
      needed: counts.hollow,
      earned: counts.filled,
      verifying: host.verifying,
      fastPathDown: host.bellDown,
      extraTab: host.deps.hold?.hasTab ?? false,
    );
    final state = (
      text.needed,
      text.earned,
      text.verifying,
      text.fastPathDown,
      text.extraTab,
    );
    if (state == _painted) return;
    _painted = state;
    host.screen.strip(text);
  }
}
