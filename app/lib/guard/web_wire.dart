/// The bytes of the status API as Python's `BaseHTTPRequestHandler` reads and
/// writes them (`_web_server.py`).
///
/// Written by hand because `HttpServer` answers HTTP/1.1 with other headers and
/// refusals, and the Python is HTTP/1.0 with one answer per connection.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// The status, the content type (without charset) and the body of a `GET`.
typedef WebPage = (int status, String type, List<int> body);

const _maxLine = 65536;
const _maxHeaders = 100;

const _errors = {
  400: ('Bad Request', 'Bad request syntax or unsupported method'),
  414: ('URI Too Long', 'URI is too long'),
  431: (
    'Request Header Fields Too Large',
    'The server is unwilling to process the request because its header '
        'fields are too large',
  ),
  501: ('Not Implemented', 'Server does not support this operation'),
  505: ('HTTP Version Not Supported', 'Cannot fulfill request'),
};
const _reasons = {200: 'OK', 404: 'Not Found', 500: 'Internal Server Error'};

/// What `str.split()` splits at, among the bytes of latin-1.
final _blank = RegExp(r'[\x09-\x0d\x1c-\x20\x85\xa0]+');
final _number = RegExp(r'^[0-9]{1,10}$');
final _scheme = RegExp(r'^[A-Za-z][A-Za-z0-9+\-.]*:');

/// The whole answer to the request that starts with [got].
///
/// Null when more bytes are needed (never once [ended], the client having sent
/// all it will), and empty when the connection is closed without an answer.
/// [page] gets the path of a `GET`; null from it hangs up too. [now] is for
/// the `Date` header.
List<int>? webAnswer(
  List<int> got, {
  required bool ended,
  required DateTime now,
  required WebPage? Function(String path) page,
}) {
  final (first, next) = _line(got, 0, ended: ended);
  if (first == null) return null;
  if (first.length > _maxLine) return _Reply(now).error(414);
  var reply = _Reply(now);
  final line = latin1.decode(first).replaceFirst(RegExp(r'[\r\n]+$'), '');
  final words = line.split(_blank)..removeWhere((word) => word.isEmpty);
  if (words.isEmpty) return const [];
  if (words.length >= 3) {
    final version = words.last;
    final major = _major(version);
    if (major == null) {
      return reply.error(400, 'Bad request version (${_repr(version)})');
    }
    reply = _Reply(now, bare: version == 'HTTP/0.9');
    if (major >= 2) {
      final number = version.substring(version.indexOf('/') + 1);
      return reply.error(505, 'Invalid HTTP version ($number)');
    }
  }
  if (words.length < 2 || words.length > 3) {
    return _Reply(now).error(400, 'Bad request syntax (${_repr(line)})');
  }
  final [command, target, ...] = words;
  if (words.length == 2) {
    if (command != 'GET') {
      return reply.error(400, 'Bad HTTP/0.9 request type (${_repr(command)})');
    }
    reply = _Reply(now, bare: true);
  }
  reply.head = command == 'HEAD';
  if (words.length == 3) {
    // The headers change nothing, but Python reads and limits them.
    var at = next;
    for (var count = 1; ; count++) {
      final (header, after) = _line(got, at, ended: ended);
      if (header == null) return null;
      at = after;
      if (header.length > _maxLine) {
        return reply.error(
          431,
          'Line too long',
          'got more than $_maxLine bytes when reading header line',
        );
      }
      if (count > _maxHeaders) {
        return reply.error(
          431,
          'Too many headers',
          'got more than $_maxHeaders headers',
        );
      }
      if (header case [] || [10] || [13, 10]) break;
    }
  }
  if (command != 'GET') {
    return reply.error(501, 'Unsupported method (${_repr(command)})');
  }
  final path = _path(target);
  if (path == null) return const [];
  final answer = page(path);
  if (answer == null) return const [];
  final (status, type, body) = answer;
  return reply.send(status, _reasons[status]!, {
    'Content-Type': '$type; charset=utf-8',
    'Content-Length': '${body.length}',
  }, body);
}

/// The line at [start] with its newline, and where the next one begins. Null
/// while it is incomplete; a line over the limit is given as far as it came.
(List<int>?, int) _line(List<int> got, int start, {required bool ended}) {
  final newline = got.indexOf(10, start);
  if (newline >= 0) return (got.sublist(start, newline + 1), newline + 1);
  if (!ended && got.length - start <= _maxLine) return (null, start);
  return (got.sublist(min(start, got.length)), got.length);
}

/// The major number of `HTTP/x.y`; null when [version] is no such thing.
int? _major(String version) {
  if (!version.startsWith('HTTP/')) return null;
  final parts = version.substring(5).split('.');
  if (parts.length != 2 || !parts.every(_number.hasMatch)) return null;
  return int.parse(parts.first);
}

/// The path `urlsplit` finds in [target]; null where it raises.
String? _path(String target) {
  var url = target.startsWith('//')
      ? '/${target.replaceFirst(RegExp('^/+'), '')}'
      : target;
  url = url.replaceFirst(RegExp(r'^[\x00-\x20]+'), '');
  url = url.replaceFirst(_scheme, '');
  if (url.startsWith('//')) {
    final rest = url.substring(2);
    final end = rest.indexOf(RegExp('[/?#]'));
    final host = end < 0 ? rest : rest.substring(0, end);
    if (host.contains('[') != host.contains(']')) return null;
    url = end < 0 ? '' : rest.substring(end);
  }
  return url.split('#').first.split('?').first;
}

/// [text] as Python's `repr` writes a string of latin-1.
String _repr(String text) {
  final quote = text.contains("'") && !text.contains('"') ? '"' : "'";
  final out = StringBuffer(quote);
  for (final unit in text.codeUnits) {
    final char = String.fromCharCode(unit);
    out.write(switch (unit) {
      9 => r'\t',
      10 => r'\n',
      13 => r'\r',
      < 32 ||
      >= 127 && <= 160 ||
      173 => '\\x${unit.toRadixString(16).padLeft(2, '0')}',
      _ => char == quote || char == r'\' ? '\\$char' : char,
    });
  }
  return '$out$quote';
}

/// One answer: HTTP/0.9 gets the body alone, `HEAD` no body.
class _Reply {
  new(this.now, {this.bare = false});

  final DateTime now;
  final bool bare;
  bool head = false;

  List<int> send(
    int status,
    String reason,
    Map<String, String> headers,
    List<int> body,
  ) {
    if (bare) return body;
    final lines = [
      'HTTP/1.0 $status $reason',
      'Server: leetcode-guard-web',
      'Date: ${HttpDate.format(now)}',
      for (final MapEntry(:key, :value) in headers.entries) '$key: $value',
    ];
    return [...latin1.encode('${lines.join('\r\n')}\r\n\r\n'), ...body];
  }

  /// Python's `send_error`: an HTML page, with the message as the reason.
  List<int> error(int code, [String? message, String? explain]) {
    final (short, long) = _errors[code]!;
    final said = message ?? short;
    String escape(String text) => text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    final body = utf8.encode('''
<!DOCTYPE HTML>
<html lang="en">
    <head>
        <meta charset="utf-8">
        <style type="text/css">
            :root {
                color-scheme: light dark;
            }
        </style>
        <title>Error response</title>
    </head>
    <body>
        <h1>Error response</h1>
        <p>Error code: $code</p>
        <p>Message: ${escape(said)}.</p>
        <p>Error code explanation: $code - ${escape(explain ?? long)}.</p>
    </body>
</html>
''');
    return send(code, said, {
      'Connection': 'close',
      'Content-Type': 'text/html;charset=utf-8',
      'Content-Length': '${body.length}',
    }, head ? const [] : body);
  }
}
