/// Transcript parsing and pasteable-snippet detection for the no-solution gate
/// (`leetcode_coach/gate_detector.py`). A snippet is pasteable when a code span
/// or fenced block uses an identifier of the starter signature together with a
/// call, spread or assignment, unless kuhy or the fetched problem already has
/// it.
library;

import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// One JSON object of a transcript.
typedef Turn = Map<String, Object?>;

const _keywords = {
  'function', 'return', 'const', 'let', 'var', 'self', 'def', 'class', //
  'this', 'new', 'true', 'false', 'null', 'None', 'int', 'str', 'list',
  'number', 'string', 'void',
};
final _code = RegExp(r'```.*?```|`[^`\n]+`', dotAll: true);
final _signature = RegExp(
  '(?:function$pySpace*($pyWord*)|def$pySpace+($pyWord+)'
  '|($pyWord+)$pySpace*=$pySpace*(?:function)?)$pySpace*'
  r'\(([^)]*)\)',
  unicode: true,
);

// User-role messages that are not kuhy: the injected skill body and the hook's
// own block reason, which quotes the snippet and must not whitelist it.
const _notKuhy = ['Base directory for this skill', 'Stop hook feedback:'];

// Single letters are too common in prose and toy code.
const _minIdentifier = 2;
const _languages = ['javascript', 'js', 'python', 'typescript'];

/// What `str.splitlines` cuts at.
final _lineEnd = RegExp('\r\n|[\n\r\v\f\x1c\x1d\x1e\x85\u2028\u2029]');
final _fenced = RegExp(r'```\n?(.*?)```', dotAll: true);
final _comments = RegExp(r'/\*.*?\*/|//[^\n]*|#[^\n]*', dotAll: true);
final _stars = RegExp(r'^\*+');
final _ticks = RegExp(r'^`+|(?<!`)`+$');
final _assigns = RegExp(r'[(=]|\.\.\.');

/// Every JSON object in a JSONL transcript, in order.
List<Turn> transcriptLines(String raw) {
  final lines = raw.split(_lineEnd);
  if (lines.last.isEmpty) lines.removeLast();
  final turns = <Turn>[];
  for (final line in lines) {
    try {
      if (decodeLine(line) case final Turn turn) turns.add(turn);
    } on FormatException catch (error) {
      guardLog('skipping a transcript line that is not JSON: $error');
    }
  }
  return turns;
}

/// `message.content`: a string or a list of content blocks.
Object? _content(Turn turn) => switch (turn['message']) {
  final Map<String, Object?> message => message['content'] ?? '',
  _ => '',
};

List<Turn> _blocks(Object? content) =>
    content is List<Object?> ? content.whereType<Turn>().toList() : const [];

String _textField(Turn block) => switch (block['text']) {
  final String text => text,
  _ => '',
};

/// All text in [turn], tool results included.
String textOf(Turn turn) {
  final content = _content(turn);
  if (content is String) return content;
  final parts = <String>[];
  for (final block in _blocks(content)) {
    if (block['type'] == 'text') {
      parts.add(_textField(block));
    } else if (block['type'] == 'tool_result') {
      parts.add(switch (block['content']) {
        final String inner => inner,
        final inner => _blocks(inner).map(_textField).join(' '),
      });
    }
  }
  return parts.join('\n');
}

/// Only what kuhy typed: no tool results, skill body or echoed hook reason.
String kuhyText(Turn turn) {
  final content = _content(turn);
  final texts = content is String
      ? [content]
      : [
          for (final block in _blocks(content))
            if (block['type'] == 'text') _textField(block),
        ];
  return texts.where((t) => !_notKuhy.any(t.startsWith)).join('\n');
}

/// Function and parameter names of every signature in [code].
Set<String> _signatureNames(String code) {
  final names = <String>{};
  for (final found in _signature.allMatches(code)) {
    for (var group = 1; group <= 3; group++) {
      final name = found[group];
      if (name != null && name.isNotEmpty) names.add(name);
    }
    for (final raw in found[4]!.split(',')) {
      final head = pyStrip(raw).split(':').first.split('=').first;
      final param = pyStrip(head).replaceFirst(_stars, '');
      if (param.isNotEmpty) names.add(param);
    }
  }
  return names;
}

/// Function and parameter names from the fetched `## Starter code` block.
Set<String> starterIdentifiers(List<Turn> turns) {
  const heading = '## Starter code';
  for (final turn in turns) {
    if (turn['type'] != 'user') continue;
    final text = textOf(turn);
    final at = text.indexOf(heading);
    if (at < 0) continue;
    final block = text.substring(at + heading.length);
    // The starter's test harness sits in a comment; its helpers are not ours.
    final code = (_fenced.firstMatch(block)?[1] ?? block).replaceAll(
      _comments,
      '',
    );
    return {
      for (final name in _signatureNames(code))
        if (name.runes.length >= _minIdentifier && !_keywords.contains(name))
          name,
    };
  }
  return {};
}

/// Everything a reply may quote: kuhy's messages and the fetched problem.
String allowedText(List<Turn> turns) {
  final parts = <String>[];
  for (final turn in turns) {
    if (turn['type'] != 'user') continue;
    parts.add(kuhyText(turn));
    for (final block in _blocks(_content(turn))) {
      if (block['type'] != 'tool_result') continue;
      parts.add(
        textOf({
          'message': {
            'content': [block],
          },
        }),
      );
    }
  }
  return squash(parts.join('\n'));
}

String _body(String snippet) {
  final body = pyStrip(snippet.replaceAll(_ticks, ''));
  if (!_languages.any(body.startsWith)) return body;
  final newline = body.indexOf('\n');
  return newline < 0 ? '' : body.substring(newline + 1);
}

bool _uses(String body, String identifier) => RegExp(
  '$pyBound${RegExp.escape(identifier)}$pyBound',
  unicode: true,
).hasMatch(body);

// Whole-token: the harness has `...argsArr`; it must not admit `...args`.
bool _quoted(String probe, String allowed) => RegExp(
  '(?<!$pyWord)${RegExp.escape(probe)}(?!$pyWord)',
  unicode: true,
).hasMatch(allowed);

/// Code in [reply] that uses a starter identifier and is not a quote.
List<String> offendingSnippets(
  String reply,
  Set<String> identifiers,
  String allowed,
) {
  final bad = <String>[];
  for (final found in _code.allMatches(reply)) {
    final body = _body(found[0]!);
    if (!_assigns.hasMatch(body)) continue;
    if (!identifiers.any((i) => _uses(body, i))) continue;
    var probe = squash(body);
    if (probe.endsWith('...')) probe = probe.substring(0, probe.length - 3);
    probe = pyStrip(probe);
    if (probe.isNotEmpty && _quoted(probe, allowed)) continue;
    bad.add(String.fromCharCodes(squash(body).runes.take(80)));
  }
  return bad;
}
