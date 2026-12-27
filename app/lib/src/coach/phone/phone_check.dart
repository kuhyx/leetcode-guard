/// What a reply on the phone may not hold: any code, and the name of a
/// pattern that kuhy has not named.
///
/// The PC lets some code through, as it knows the starter and has a Stop hook.
/// The phone has neither, so it is stricter: no code at all, from no engine,
/// also not when kuhy types `reveal`. When in doubt it refuses.
library;

import 'package:leetcode_guard/guard/coach/toolbox.dart';

final _fence = RegExp('```|~~~|<code|<pre');
final _indented = RegExp(r'^(?: {4}|\t)\s*\S.*[=(\[{:;]', multiLine: true);
final _header = RegExp(
  r'^\W*(?:(?:async\s+)?(?:def|function|class)\s+\w+\s*[({:]'
  r'|(?:for|while|if|elif|else\s+if|switch)\b.*[:{]\s*$'
  r'|(?:for|while|if)\s*\(.*[;)]'
  r'|return\b.*[;()\[\]+*/%^]|(?:const|let|var|import|from)\s+\w+\s*[=.;{])',
  multiLine: true,
);
final _assign = RegExp(
  r'(?<![=<>!\w])[A-Za-z_]\w*(?:\[[^\]\n]*\]|\.\w+)*\s*'
  r'(?:[-+*/%&|^]|\*\*|//|<<|>>|:)?=(?!=)\s*\S',
);
final _call = RegExp(r'\w\.\w+\([^)\n]*\)|=>|\);|\+\+|--\w|\w--|&&|\|\|');
// Code that sits inside a sentence.
final _inline = RegExp(
  r'\blambda(?:\s+\w+(?:\s*,\s*\w+)*)?\s*:'
  r'|\bfor\s+\w+(?:\s*,\s*\w+)*\s+in\s+[^:\n]+:\s*\S'
  r'|\b(\w+)\b[^\n.?!]{0,20}?\bfor\s+\1\s+in\b'
  r'|\b[A-Za-z_]\w*\s*(?:\^|<<|>>)\s*[A-Za-z_(]',
);
final _span = RegExp('`([^`\n]+)`');
final _spanCode = RegExp(
  r'[;{}]|(?<![<>!=])=(?!=)|\b(?:for|while|return|def|function|lambda)\b|'
  r'\bif\b.*[:?]',
);

/// Why [reply] may not be shown; empty when it may. [said] is all that kuhy
/// wrote: a name that he used first is no leak.
List<String> phoneFindings(String reply, List<String> said, Toolbox box) => [
  if (_fence.hasMatch(reply)) 'a code block',
  for (final code in [_indented, _header, _assign, _call, _inline])
    if (code.firstMatch(reply)?[0] case final String found)
      'code: ${found.trim()}',
  for (final span in _span.allMatches(reply))
    if (_spanCode.hasMatch(span[1]!)) 'code: ${span[1]}',
  for (final name in leakedNames(reply, said, box)) 'the name "$name"',
];
