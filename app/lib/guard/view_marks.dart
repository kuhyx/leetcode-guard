/// The lock's smaller marks: acknowledged solves and warning notes
/// (`_viewmodel_marks.py`).
library;

import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/view_rows.dart';

/// How many solved problems the status line names before it counts; more
/// would grow wider than the screen.
const acceptedNames = 2;

/// Credits the solves that just emptied a row; empty when there are none.
String acceptedPrefix(List<String> dropped) {
  if (dropped.isEmpty) return '';
  var named = dropped.take(acceptedNames).join(', ');
  if (dropped.length > acceptedNames) {
    named = '$named +${dropped.length - acceptedNames}';
  }
  return '${Glyph.solved} $named${Glyph.sep}';
}

/// Only what changes what the user should trust: an unfiltered list, an
/// unreadable ledger key, refused credits.
List<String> notesFor(GateDecision decision, ViewSource source) => [
  if (source.auth.cookies == null) Glyph.signedOut,
  if (!decision.balance.integrityOk) Glyph.unsigned,
  if (decision.balance.discounted != 0)
    '${Glyph.refused} ${decision.balance.discounted}',
];
