/// A problem statement's HTML as markdown (`html.parser` as
/// `fetch_problem.dart` uses it).
///
/// It reads tags, comments and references as Python's parser does, so a
/// broken page gives the same text. Like there, what follows an unfinished
/// tag or an unfinished `&name` at the end is left out.
library;

import 'package:leetcode_guard/guard/coach/html_entities.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/sync_records.dart' show pythonStrip;

const _gap = r'[\t\n\r\f ]';
const _value =
    '(?:$_gap*=$_gap*(?:'
    "'[^']*'"
    '|"[^"]*"'
    r'''|(?!['"])[^>\t\n\r\f ]*))?''';
const _name = r'''(?<=['"\t\n\r\f /])[^\t\n\r\f />][^\t\n\r\f /=>]*''';

/// The name of a tag, and the white space after it.
final _tagName = RegExp('([a-zA-Z][^\\t\\n\\r\\f />]*)(?:$_gap|/(?!>))*');

/// One attribute of a tag.
final _attribute = RegExp('$_name$_value(?:$_gap|/(?!>))*');

/// A tag from its name to its `>`, which a `>` in quotes does not end.
final _wholeTag = RegExp(
  r'[a-zA-Z][^\t\n\r\f />]*[\t\n\r\f /]*'
  '(?:$_name$_value[\\t\\n\\r\\f /]*)*>?',
);

final _letter = RegExp('[a-zA-Z]');
final _commentEnd = RegExp('--!?>');
final _emptyComment = RegExp('-?>');
final _referenceEnd = RegExp(r'[\t\n\r\f ;]');

/// Elements whose content is no HTML.
const _raw = {'script', 'style', 'xmp', 'iframe', 'noembed', 'noframes'};

/// Elements whose content is text with references.
const _plain = {'textarea', 'title'};

const _open = {
  'p': '\n',
  'div': '\n',
  'ul': '\n',
  'ol': '\n',
  'li': '\n- ',
  'br': '\n',
};
const _close = {'p': '\n', 'div': '\n'};
const _both = {'strong': '**', 'b': '**', 'em': '_', 'i': '_'};

class _Markdown {
  final StringBuffer out = StringBuffer();
  bool _inPre = false;
  bool _inCode = false;

  void start(String tag) {
    if (tag == 'pre') {
      _inPre = true;
      out.write('\n```\n');
    } else if (tag == 'code' && !_inPre) {
      _inCode = true;
      out.write('`');
    } else {
      out.write(_open[tag] ?? _both[tag] ?? '');
    }
  }

  void end(String tag) {
    if (tag == 'pre') {
      _inPre = false;
      out.write('\n```\n');
    } else if (tag == 'code' && _inCode) {
      _inCode = false;
      out.write('`');
    } else {
      out.write(_close[tag] ?? _both[tag] ?? '');
    }
  }

  void text(String data) =>
      out.write(_inPre ? data : data.replaceAll(_spaces, ' '));
}

final _spaces = RegExp('$pythonSpace+');

class _Parser {
  new(this.html);

  final String html;
  final _Markdown markdown = _Markdown();

  /// The end of the element whose content is not read as HTML.
  RegExp? _elementEnd;
  bool _references = true;

  void read() {
    var at = 0;
    while (at < html.length) {
      final stop = _textEnd(at);
      if (stop == null) return;
      if (at < stop) {
        final text = html.substring(at, stop);
        markdown.text(_references ? unescapeHtml(text) : text);
      }
      if (stop == html.length) return;
      final next = _markup(stop);
      if (next == null) return;
      at = next;
    }
  }

  /// Where the text at [from] ends, or null when that cannot be known.
  int? _textEnd(int from) {
    if (_elementEnd case final end?) {
      return end.allMatches(html, from).firstOrNull?.start;
    }
    final tag = html.indexOf('<', from);
    if (tag >= 0) return tag;
    // The last `&` may be the start of a reference that is cut off.
    final last = html.lastIndexOf('&');
    final near = last >= from && last >= html.length - 34;
    return near && !html.contains(_referenceEnd, last) ? null : html.length;
  }

  /// Reads what starts with the `<` at [at] and gives where it ends, or null
  /// when it does not.
  int? _markup(int at) {
    if (_letter.matchAsPrefix(html, at + 1) != null) return _startTag(at);
    if (html.startsWith('</', at)) return _endTag(at);
    if (html.startsWith('<!--', at)) {
      return (_emptyComment.matchAsPrefix(html, at + 4) ??
              _commentEnd.allMatches(html, at + 4).firstOrNull)
          ?.end;
    }
    if (html.startsWith('<![CDATA[', at)) return _after(']]>', at + 9);
    if (html.startsWith('<?', at) || html.startsWith('<!', at)) {
      return _after('>', at + 2);
    }
    if (at + 1 == html.length) return null;
    markdown.text('<');
    return at + 1;
  }

  int? _after(String mark, int from) {
    final found = html.indexOf(mark, from);
    return found < 0 ? null : found + mark.length;
  }

  /// The end of the tag whose name is at [name].
  int? _tagEnd(int name) {
    final end = _wholeTag.matchAsPrefix(html, name)!.end;
    return html[end - 1] == '>' ? end : null;
  }

  int? _startTag(int at) {
    final end = _tagEnd(at + 1);
    if (end == null) return null;
    final name = _tagName.matchAsPrefix(html, at + 1)!;
    final tag = name[1]!.toLowerCase();
    var next = name.end;
    while (next < end) {
      final attribute = _attribute.matchAsPrefix(html, next);
      if (attribute == null) break;
      next = attribute.end;
    }
    markdown.start(tag);
    if (html.startsWith('/', next)) {
      markdown.end(tag);
    } else if (tag == 'plaintext') {
      _keep(RegExp(r'$'), references: false);
    } else if (_raw.contains(tag) || _plain.contains(tag)) {
      _keep(
        RegExp('</$tag(?=[\\t\\n\\r\\f />])', caseSensitive: false),
        references: _plain.contains(tag),
      );
    }
    return end;
  }

  void _keep(RegExp end, {required bool references}) {
    _elementEnd = end;
    _references = references;
  }

  int? _endTag(int at) {
    if (_letter.matchAsPrefix(html, at + 2) == null) {
      return _after('>', at + 2);
    }
    final end = _tagEnd(at + 2);
    if (end == null) return null;
    markdown.end(_tagName.matchAsPrefix(html, at + 2)![1]!.toLowerCase());
    _elementEnd = null;
    _references = true;
    return end;
  }
}

final _manyBlank = RegExp('\n{3,}');

/// [html] as markdown-like text; `<pre>` keeps its line breaks and spaces.
String htmlToText(String html) {
  final parser = _Parser(html)..read();
  return pythonStrip('${parser.markdown.out}'.replaceAll(_manyBlank, '\n\n'));
}
