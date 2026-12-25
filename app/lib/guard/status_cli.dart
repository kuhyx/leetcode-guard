/// The one-line status commands the tray icon uses (`status_cli.py`).
///
/// Both lines are read from files on disk; nothing here writes anything.
library;

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/status_full.dart';
import 'package:leetcode_guard/guard/status_timer.dart';

/// One word for the tray icon's colour.
///
/// `lock` when the gate would lock now, `warn` when nothing is banked beyond
/// today, `ok` otherwise.
String stateWord(FullStatus full) {
  if (full.gate.verdict.locked) return 'lock';
  return full.gate.balance.available <= 0 ? 'warn' : 'ok';
}

/// One line of glyphs for the tray tooltip: what is owed or that nothing is,
/// the credits, today's price and any debt.
String trayLine(FullStatus full) {
  final gate = full.gate;
  if (gate.verdict.state == 'not-started') return Glyph.notStarted;
  return [
    if (gate.verdict.locked) dots(gate.verdict.needed) else Glyph.solved,
    '${Glyph.credit} ${gate.balance.available}',
    '${Glyph.today} ${gate.cost}',
    if (gate.debt.outstanding > 0) '${Glyph.debt} ${gate.debt.outstanding}',
  ].join(Glyph.sep);
}

/// `--state` prints the word, anything else the line; the exit code is 0.
Future<int> statusCli(
  List<String> args, {
  required GuardFiles files,
  required OrderPaths paths,
  required HmacKey? key,
  required DateTime now,
  required void Function(String text) out,
  Systemctl systemctl = runSystemctl,
  Which which = findProgram,
}) async {
  final full = await gatherFull(
    files: files,
    paths: paths,
    key: key,
    now: now,
    systemctl: systemctl,
    which: which,
  );
  final said = args.contains('--state') ? stateWord(full) : trayLine(full);
  out(said);
  return 0;
}
