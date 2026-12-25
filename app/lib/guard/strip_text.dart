/// What the study strip says while an exercise is open
/// (`_study_strip_text.py`).
library;

import 'package:leetcode_guard/guard/glyphs.dart';

/// One state of the strip.
class StripText {
  /// Owed and earned credits, and what is being waited for.
  const new({
    required this.needed,
    this.earned,
    this.verifying = false,
    this.fastPathDown = false,
    this.extraTab = false,
  });

  /// Credits still owed.
  final int needed;

  /// Credits earned today; null when they could not be read, which is drawn as
  /// no filled dot.
  final int? earned;

  /// The browser reported a solve and LeetCode is being asked.
  final bool verifying;

  /// The browser's bell does not work: a solve waits for the next poll.
  final bool fastPathDown;

  /// LeetCode is held on the screen, so there is an extra tab to turn to.
  final bool extraTab;

  /// The heading. It is where a dead bell is admitted.
  String get title =>
      fastPathDown ? '${Glyph.watching} ${Glyph.noEntry}' : Glyph.watching;

  /// The line shown while a solve is checked, else empty. The dots never move
  /// on the browser's word alone.
  String get headline => verifying ? '${Glyph.solved} …' : '';

  /// Whether nothing is owed: a check mark takes the place of the dots.
  bool get paid => needed <= 0;

  /// Filled dots.
  int get filled => paid ? 0 : earned ?? 0;

  /// Hollow dots.
  int get hollow => paid ? 0 : needed;
}
