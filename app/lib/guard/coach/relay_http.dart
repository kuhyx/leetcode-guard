/// The desktop's loopback API on 127.0.0.1:8777
/// (DOCS-coach-relay.md 1 and 4).
///
/// It binds the loopback address, refuses a `Host` other than its own (DNS
/// rebinding), takes POST bodies only as `application/json` and grants no
/// preflight. It reads the raw socket, as `web_server.dart` does: `HttpServer`
/// would rewrite the path and refuse a bad `Content-Length` itself.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/relay_lane.dart';
import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:leetcode_guard/guard/coach_files.dart' show decodeLine;
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;
import 'package:leetcode_guard/guard/sync_records.dart' show pythonStrip;

/// The route the one POST goes to.
const relayRequestsPath = '/coach/requests';

const _serverName = 'leetcode-coach-relay';

/// The most bytes of a request line and headers that are read.
const _maxHead = 65536;

final _number = RegExp(r'^[+-]?[0-9]+(_[0-9]+)*$');
final _spaces = RegExp(r'\s+');
final _escapes = RegExp('(%[0-9a-fA-F]{2})+');

const _reasons = {
  200: 'OK',
  202: 'Accepted',
  400: 'Bad Request',
  403: 'Forbidden',
  404: 'Not Found',
  413: 'Request Entity Too Large',
  415: 'Unsupported Media Type',
  431: 'Request Header Fields Too Large',
  501: 'Not Implemented',
};

typedef _Reply = ({int status, Object? payload});

_Reply _error(int status, String code, String error) =>
    (status: status, payload: {'ok': false, 'code': code, 'error': error});

/// One request line with its headers; the first of a repeated header wins.
typedef _Head = ({String method, String target, Map<String, String> headers});

_Head? _parseHead(String text) {
  final lines = [for (final l in text.split('\n')) l.replaceAll('\r', '')];
  final words = lines.first.split(_spaces)..removeWhere((w) => w.isEmpty);
  if (words.length != 3 || !words[2].startsWith('HTTP/')) return null;
  final headers = <String, String>{};
  for (final line in lines.skip(1)) {
    final colon = line.indexOf(':');
    if (colon <= 0) continue;
    headers.putIfAbsent(
      line.substring(0, colon).toLowerCase(),
      () => line.substring(colon + 1).trimLeft(),
    );
  }
  return (method: words[0], target: words[1], headers: headers);
}

String _unquote(String text) => text.replaceAllMapped(_escapes, (m) {
  final run = m[0]!;
  return utf8.decode([
    for (var i = 1; i < run.length; i += 3)
      int.parse(run.substring(i, i + 2), radix: 16),
  ], allowMalformed: true);
});

/// `parse_qs(query).get(key, [None])[0]`: a blank value does not count.
String? _queryValue(String query, String key) {
  for (final part in query.split('&')) {
    final equals = part.indexOf('=');
    if (equals < 0 || equals == part.length - 1) continue;
    String clean(String s) => _unquote(s.replaceAll('+', ' '));
    if (clean(part.substring(0, equals)) == key) {
      return clean(part.substring(equals + 1));
    }
  }
  return null;
}

/// The declared body length; -1 for one that is no number.
int _length(String? header) {
  if (header == null) return 0;
  final text = pythonStrip(header);
  if (!_number.hasMatch(text)) {
    guardLog('a POST with a bad Content-Length');
    return -1;
  }
  final value = BigInt.parse(text.replaceAll('_', ''));
  if (value.isNegative) return -1;
  return value > BigInt.from(maxReqBytes) ? maxReqBytes + 1 : value.toInt();
}

/// The four GET routes and the one POST.
class RelayHttp {
  /// What the API serves: the lane, the backend's published state and the
  /// heartbeat.
  new({
    required this.lane,
    required this.state,
    required this.chatAfter,
    required this.heartbeat,
  });

  /// Where requests go.
  final Lane lane;

  /// The published state.
  final Map<String, Object?> Function() state;

  /// Chat lines after a key, all of them when null.
  final Map<String, Object?> Function(String? after) chatAfter;

  /// The heartbeat object, `beat` as unix ms.
  final Map<String, Object?> Function() heartbeat;

  ServerSocket? _server;
  final Set<Socket> _open = {};

  /// The bound port, or null when not listening.
  int? get port => _server?.port;

  /// Binds and serves; throws [SocketException] on a taken port.
  Future<void> start(String host, int wanted) async {
    final server = await ServerSocket.bind(host, wanted);
    // A failed accept must not end the process.
    server.handleError(_lost).listen(_accept);
    _server = server;
  }

  /// Closes the port and every open connection. Safe to call again.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close();
    for (final socket in _open.toList()) {
      socket.destroy();
    }
    _open.clear();
  }

  void _lost(Object error) => guardLog('$_serverName: $error');

  void _accept(Socket socket) {
    _open.add(socket);
    final got = BytesBuilder(copy: false);
    var answered = false;

    void hangUp() {
      socket.destroy();
      _open.remove(socket);
    }

    Future<void> send(List<int> bytes) async {
      try {
        socket.add(bytes);
        await socket.close();
      } on SocketException catch (error) {
        _lost(error);
      }
      hangUp();
    }

    void take({required bool ended}) {
      if (answered) return;
      try {
        final List<int>? reply;
        (answered, reply) = _answer(got.toBytes(), ended: ended);
        if (!answered) return;
        // No answer is a closed connection, as in Python.
        reply == null ? hangUp() : unawaited(send(reply));
      } on Object catch (error, trace) {
        // One bad request drops its connection and nothing else.
        answered = true;
        guardLog('$_serverName: request failed: $error\n$trace');
        hangUp();
      }
    }

    // A client that resets the connection must not end the relay.
    unawaited(socket.done.then((_) {}, onError: _lost));
    socket.listen(
      (chunk) {
        got.add(chunk);
        take(ended: false);
      },
      onDone: () => take(ended: true),
      onError: (Object error) {
        _lost(error);
        hangUp();
      },
    );
  }

  /// Whether the connection is done with, and the bytes to send if any.
  (bool, List<int>?) _answer(Uint8List got, {required bool ended}) {
    final text = latin1.decode(got);
    final end = RegExp('\n\r?\n').firstMatch(text);
    if (end == null) {
      if (text.length > _maxHead) return (true, _wire(_tooLong));
      if (!ended) return (false, null);
      if (text.isEmpty) return (true, null);
    }
    final head = _parseHead(end == null ? text : text.substring(0, end.start));
    if (head == null) {
      return (true, _wire(_error(400, 'bad_request', 'bad request line')));
    }
    if (head.method != 'GET' && head.method != 'POST') {
      return (true, _wire(_error(501, 'bad_request', 'unsupported method')));
    }
    final host = head.headers['host'] ?? '';
    if (host != '127.0.0.1:$port' && host != 'localhost:$port') {
      guardLog("refused a request for Host '$host'");
      return (true, _wire(_error(403, 'bad_host', 'loopback only')));
    }
    var target = head.target;
    if (target.startsWith('//')) {
      target = '/${target.replaceFirst(RegExp('^/+'), '')}';
    }
    final url = target.split('#').first;
    final question = url.indexOf('?');
    final path = question < 0 ? url : url.substring(0, question);
    final query = question < 0 ? '' : url.substring(question + 1);
    if (head.method == 'GET') return (true, _wire(_get(path, query)));
    final body = Uint8List.sublistView(got, end?.end ?? got.length);
    return _post(path, head.headers, body, ended: ended);
  }

  static const _Reply _tooLong = (
    status: 431,
    payload: {'ok': false, 'code': 'bad_request', 'error': 'headers too long'},
  );

  List<int> _wire(_Reply reply) {
    final body = utf8.encode(unicodeJson(reply.payload));
    final head = [
      'HTTP/1.0 ${reply.status} ${_reasons[reply.status]}',
      'Server: $_serverName',
      'Date: ${HttpDate.format(DateTime.now())}',
      'Content-Type: application/json',
      'Content-Length: ${body.length}',
      'Cache-Control: no-store',
    ].join('\r\n');
    return [...latin1.encode('$head\r\n\r\n'), ...body];
  }

  _Reply _get(String path, String query) {
    switch (path) {
      case '/coach/state':
        return (status: 200, payload: state());
      case '/coach/heartbeat':
        return (status: 200, payload: heartbeat());
      case '/coach/chat':
        return (status: 200, payload: chatAfter(_queryValue(query, 'after')));
    }
    if (!path.startsWith('$relayRequestsPath/')) {
      return _error(404, 'not_found', 'no such route');
    }
    final rid = path.substring(relayRequestsPath.length + 1);
    if (!ridPattern.hasMatch(rid) || !lane.known(rid)) {
      return _error(404, 'unknown_rid', 'no such request');
    }
    return (status: 200, payload: {'result': lane.result(rid)});
  }

  (bool, List<int>?) _post(
    String path,
    Map<String, String> headers,
    Uint8List body, {
    required bool ended,
  }) {
    (bool, List<int>?) done(_Reply reply) => (true, _wire(reply));
    if (path != relayRequestsPath) {
      return done(_error(404, 'not_found', 'no such route'));
    }
    final type = (headers['content-type'] ?? '').split(';').first;
    if (pythonStrip(type) != 'application/json') {
      return done(_error(415, 'bad_request', 'JSON bodies only'));
    }
    final length = _length(headers['content-length']);
    if (length > maxReqBytes) {
      return done(_error(413, 'bad_request', 'too big'));
    }
    if (length < 0) return done(_error(400, 'bad_request', 'bad length'));
    if (body.length < length && !ended) return (false, null);
    final bytes = body.length > length ? body.sublist(0, length) : body;
    final Object? raw;
    try {
      raw = bytes.isEmpty ? null : decodeLine(utf8.decode(bytes));
    } on FormatException catch (error) {
      guardLog('a POST body that is not JSON: $error');
      return done(_error(400, 'bad_request', 'not JSON'));
    }
    return raw == null ? (true, null) : done(_queue(raw));
  }

  /// 202 for a queued request, 200 with its result when already known.
  _Reply _queue(Object raw) {
    final Request request;
    try {
      request = parseRequest(raw, 'desktop');
    } on BadRidError catch (error) {
      guardLog('desktop request refused: $error');
      return _error(400, 'bad_request', '$error');
    } on BadRequestError catch (error) {
      guardLog('bad desktop request: $error');
      final rid = raw is Map ? '${raw['rid']}' : '';
      var known = lane.result(rid);
      if (known == null) {
        known = failureResult('bad_request', '$error', at: lane.now());
        lane.finish(rid, 'desktop', known);
      }
      return (status: 200, payload: known);
    }
    final result = lane.submit(request);
    return result == null
        ? (status: 202, payload: {'rid': request.rid})
        : (status: 200, payload: result);
  }
}
