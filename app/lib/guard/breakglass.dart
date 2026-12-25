/// The way out when the lock itself is broken (`_breakglass.py`).
///
/// It is always on the lock, whatever else is wrong, and it says what works
/// now: a key that this lock has turned off is shown as turned off.
library;

import 'package:leetcode_guard/guard/glyphs.dart';

/// Stops the lock from any shell of this user.
const stopCommand = 'systemctl --user stop leetcode-guard.service';

/// The lines to show, in order; they hold no words but what he types.
///
/// [consoleOff] says that the lock keeps him from the text consoles. [stop] is
/// what stops the process that owns this lock: the evening's gate belongs to
/// another service.
List<String> breakglassLines({
  required bool consoleOff,
  String stop = stopCommand,
}) => [
  '${Glyph.console} Ctrl+Alt+F2${consoleOff ? ' ${Glyph.noEntry}' : ''}',
  '${Glyph.prompt} $stop',
  if (consoleOff)
    // It clears every other keyboard option too.
    '${Glyph.restore} setxkbmap -option ""  ${Glyph.blind}'
  else
    '${Glyph.back} Ctrl+Alt+F1',
];
