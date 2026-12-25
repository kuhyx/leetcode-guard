/// Step 3, the toolbox pick, graded mechanically against the answer key
/// (`leetcode_coach/relay/toolbox_grade.py`).
///
/// An `alsoAccepted` pick stands in for one key entry not picked. A combined
/// key entry ("a + b") also counts when every part is picked. Feedback names
/// the properties no pick has, never an entry.
library;

import 'package:leetcode_guard/guard/coach/answer_key.dart';
import 'package:leetcode_guard/guard/coach/shape.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';

/// Picks beyond the needed ones that still pass.
const maxExtras = 1;

/// The feedback when the picks have everything, but apart.
const spreadFeedback =
    'Your picks have the properties, but spread over tools that do not '
    'combine; find the tool that has them together.';

/// The line added for more than [maxExtras] extra picks.
const tooManyFeedback = 'Fewer picks: more than one of these is not needed.';

// `casefold` also folds what lowering leaves: the sharp s.
String _key(String text) =>
    squash(text).toLowerCase().replaceAll('\u00df', 'ss');

/// The entry called [name] (or with that alias).
Entry? resolveEntry(String name, Toolbox box) {
  final wanted = _key(name);
  return box.entries
      .where((e) => e.names.any((n) => _key(n) == wanted))
      .firstOrNull;
}

/// The entries a combined `a + b` entry is made of; null if not all exist.
List<Entry>? entryParts(Entry entry, Toolbox box) {
  final pieces = entry.name.split(' + ').map(pyStrip).toList();
  if (pieces.length < 2) return null;
  final found = <Entry>[];
  for (final piece in pieces) {
    final match = resolveEntry(piece, box) ?? resolveEntry('${piece}s', box);
    if (match == null || match.name == entry.name) return null;
    found.add(match);
  }
  return found;
}

/// The grade and feedback for [picks] (entry names, already resolvable).
(String, String) gradePicks(List<String> picks, Answer key, Toolbox box) {
  final chosen = {for (final p in picks) ?resolveEntry(p, box)?.name};
  final used = <String>{};
  final missing = <String>[];
  for (final name in key.entries) {
    final entry = resolveEntry(name, box);
    final made = entry == null ? null : entryParts(entry, box);
    if (chosen.contains(name)) {
      used.add(name);
    } else if (made != null && made.every((m) => chosen.contains(m.name))) {
      used.addAll(made.map((m) => m.name));
    } else {
      missing.add(name);
    }
  }
  final standIns = chosen.intersection(key.alsoAccepted.toSet());
  final extras = chosen.difference(used).difference(standIns);
  if (missing.length <= standIns.length && extras.length <= maxExtras) {
    return ('pass', '');
  }
  final verdict = used.isNotEmpty || standIns.isNotEmpty ? 'partial' : 'fail';
  return (verdict, _feedback(missing, chosen, extras, box));
}

String _feedback(
  List<String> missing,
  Set<String> chosen,
  Set<String> extras,
  Toolbox box,
) {
  final have = {
    for (final e in box.entries)
      if (chosen.contains(e.name)) ...e.properties,
  };
  final need = <String>{
    for (final name in missing)
      for (final prop
          in resolveEntry(name, box)?.properties ?? const <String>[])
        if (!have.contains(prop)) prop,
  };
  final lines = [
    for (final p in need)
      if (box.properties.containsKey(p)) '- ${propertyLine(p, box)}',
  ];
  var text = missing.isEmpty ? '' : spreadFeedback;
  if (lines.isNotEmpty) {
    const head =
        'The operation you need also has these properties, which no pick has:';
    text = [head, ...lines].join('\n');
  }
  if (extras.length > maxExtras) text = pyStrip('$text\n$tooManyFeedback');
  return text;
}
