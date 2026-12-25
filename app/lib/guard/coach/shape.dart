/// The SQL counterpart of the `req:` gate (`leetcode_coach/shape.py`): a
/// `shape:` message states the output shape and is judged mechanically. And the
/// one-line notes kuhy reads from the phase gate
/// (`leetcode_coach/gate_notes.py`).
library;

import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';

/// Who answers a shape check, in the log.
const shapeVia = 'shape';

/// A message that states an output shape.
final shapePrefix = RegExp(
  '^$pySpace*shape$pySpace*:',
  caseSensitive: false,
  unicode: true,
);

const _sqlLanguages = {
  'mysql', 'mssql', 'oraclesql', 'postgresql', 'pythondata', //
};
final _languages = RegExp(r'(?<![^\n])Languages available:([^\n]*)');
final _tags = RegExp(r'(?<![^\n])Tags:([^\n]*)');

RegExp _any(String words) => RegExp(
  '$pyBound(?:${dotlessToo(words)})$pyBound',
  caseSensitive: false,
  unicode: true,
);

/// One part of an output shape: how to spot it, and what to ask for.
final _facets = <String, ({RegExp pattern, String hint})>{
  'columns': (
    pattern: _any('columns?|fields?|headers?|named'),
    hint: 'which columns come back, named how',
  ),
  'rows': (
    pattern: _any('rows?|records?|per'),
    hint: 'what one row stands for (one row per ...)',
  ),
  'grouping': (
    pattern: _any(
      'group$pyWord*|aggregat$pyWord*|distinct|unique|per|sum|count|ungrouped',
    ),
    hint: 'how rows are grouped or aggregated, or that nothing is',
  ),
};

Set<String> _items(RegExpMatch? line) =>
    line == null ? {} : {for (final p in line[1]!.split(',')) pyStrip(p)};

/// Whether a rendered statement offers a SQL dialect or carries the Database
/// tag.
bool isSql(String statement) =>
    _items(_languages.firstMatch(statement)).any(_sqlLanguages.contains) ||
    _items(_tags.firstMatch(statement)).contains('Database');

/// The parts of the shape [text] does not state.
List<String> missingFacets(String text) => [
  for (final MapEntry(:key, :value) in _facets.entries)
    if (!value.pattern.hasMatch(text)) key,
];

/// The verdict on the shape message [text].
Check checkShape(String text) {
  final missing = missingFacets(text);
  return Check(
    missing.isEmpty ? 'pass' : 'incomplete',
    missing: missing,
    via: shapeVia,
  );
}

/// What to ask for, for each of [missing].
List<String> hints(List<String> missing) => [
  for (final name in missing)
    if (_facets[name] case final facet?) '$name: ${facet.hint}',
];

/// `prop: meaning`, or just `prop` when the meaning names an entry: that would
/// be showing kuhy the answer.
String propertyLine(String prop, Toolbox box) {
  final meaning = box.properties[prop]!;
  return leakedNames(meaning, const [], box).isEmpty ? '$prop: $meaning' : prop;
}

String _forced(String what, Check result) =>
    '[$what still incomplete (${result.missing.join(', ')}) -- '
    'code accepted anyway]';

/// The note on a requirement list's verdict.
String reqNote(
  Check result,
  int tries, {
  required bool forced,
  required int limit,
  required Toolbox box,
}) {
  if (result.via == shapeVia) {
    return shapeNote(result, tries, forced: forced, limit: limit);
  }
  if (result.verdict == 'pass') return '[req list accepted -- code is open]';
  if (result.verdict == 'unverified') {
    return '[req check unavailable -- continuing unverified, code is open]';
  }
  if (forced) return _forced('req list', result);
  final props = [for (final p in result.missing) '  - ${propertyLine(p, box)}']
      .join('\n');
  return '[req list incomplete -- it does not yet say these properties:\n'
      '$props\n'
      ' revise with req: ($tries of $limit)]';
}

/// The note on an output shape's verdict.
String shapeNote(
  Check result,
  int tries, {
  required bool forced,
  required int limit,
}) {
  if (result.verdict == 'pass') {
    return '[output shape accepted -- code is open]';
  }
  if (forced) return _forced('output shape', result);
  final lines = [for (final h in hints(result.missing)) '  - $h'].join('\n');
  return '[output shape incomplete -- it does not yet say:\n$lines\n'
      ' revise with shape: ($tries of $limit)]';
}

/// Why code is held back.
String refusal(int tries, int limit, {required bool sql}) {
  if (tries == 0) {
    if (sql) {
      return '[code held back: state the output shape first -- one message '
          'starting with shape: that says the columns, the rows and the '
          'grouping]';
    }
    return '[code held back: write the requirement list first -- one message '
        'starting with req: that lists the properties the operation must '
        'have, without naming an operation or structure]';
  }
  final gate = sql ? 'output shape' : 'req list';
  return '[code held back: the $gate is still incomplete -- revise it '
      "with ${sql ? 'shape' : 'req'}: ($tries of $limit so far)]";
}
