/// A minimal RTDB REST client: GET/PUT/PATCH/DELETE and SSE streams
/// (`leetcode_coach/relay/rtdb.py`).
///
/// Every call authenticates with `?auth=<idToken>` (RTDB REST has no header
/// form), so errors name the method, the path and the status only: never a URL
/// or an exception that may hold one.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/relay_sse.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/snapshot_rtdb.dart' show IdToken;

/// The node everything of the coach lives under.
const rtdbRoot = 'leetcode-guard/coach';

/// What RTDB replaces by its own clock.
const serverTime = {'.sv': 'timestamp'};

const Duration _connect = Duration(seconds: 15);

/// RTDB sends a keep-alive every 30 s, so this much silence is a dead stream.
const Duration _streamRead = Duration(seconds: 75);

/// A request failed; the message never contains the URL or the token.
class RtdbError implements Exception {
  /// Why.
  const new(this.message);

  /// Why.
  final String message;

  @override
  String toString() => message;
}

/// `(event, data)` of one SSE block (its lines, blank line excluded).
(String, String) parseBlock(List<String> lines) {
  var event = 'message';
  final data = <String>[];
  for (final line in lines) {
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'event') {
      event = value;
    } else if (field == 'data') {
      data.add(value);
    }
  }
  return (event, data.join('\n'));
}

/// `urllib.parse.quote(part, safe="")`.
String _quote(String part) => [
  for (final byte in utf8.encode(part))
    if (_safe.hasMatch(String.fromCharCode(byte)))
      String.fromCharCode(byte)
    else
      '%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}',
].join();

final _safe = RegExp(r'^[A-Za-z0-9_.~-]$');

/// REST calls under [rtdbRoot]; `idToken` yields a fresh token.
class Rtdb implements Streams {
  /// Binds the database. [timeout] bounds each step of a call, [streamRead]
  /// the silence of a stream.
  new(
    String databaseUrl,
    this._token, {
    this.timeout = const Duration(seconds: 30),
    this.streamRead = _streamRead,
    Duration connectTimeout = _connect,
  }) : _base = databaseUrl.replaceFirst(RegExp(r'/+$'), ''),
       _calls = HttpClient()..connectionTimeout = timeout,
       _streams = HttpClient()..connectionTimeout = connectTimeout;

  final String _base;
  final IdToken _token;

  /// The limit of each step of a call.
  final Duration timeout;

  /// The longest silence of a stream, also before its headers.
  final Duration streamRead;

  final HttpClient _calls;
  final HttpClient _streams;
  bool _closed = false;

  /// Drops every connection, so that an open [stream] ends at once.
  void close() {
    _closed = true;
    _calls.close(force: true);
    _streams.close(force: true);
  }

  /// The REST URL of [path] (relative to the coach root), no token.
  String url(String path) {
    final rel = [
      for (final part in path.split('/'))
        if (part.isNotEmpty) _quote(part),
    ].join('/');
    return rel.isEmpty ? '$_base/$rtdbRoot.json' : '$_base/$rtdbRoot/$rel.json';
  }

  /// Sends, following redirects with the same method (RTDB answers 307).
  Future<HttpClientResponse> _send(
    HttpClient client,
    String method,
    Uri target, {
    required Duration limit,
    List<int>? body,
    String? accept,
  }) async {
    var uri = target;
    for (var hop = 0; hop < 30; hop++) {
      if (_closed) throw const SocketException('closed');
      final request = await client.openUrl(method, uri).timeout(limit);
      request.followRedirects = false;
      if (accept != null) request.headers.set('accept', accept);
      if (body != null) {
        request
          ..contentLength = body.length
          ..add(body);
      }
      final response = await request.close().timeout(
        limit,
        onTimeout: () {
          request.abort();
          throw TimeoutException('no answer');
        },
      );
      final location = response.headers.value('location');
      if (!response.isRedirect && response.statusCode != 307 ||
          location == null) {
        return response;
      }
      await response.drain<void>().timeout(limit);
      uri = uri.resolve(location);
    }
    throw const HttpException('too many redirects');
  }

  Future<String> _call(
    String method,
    String path, [
    Object? value,
    bool body = false,
  ]) async {
    final target = Uri.parse(url(path)).replace(
      queryParameters: {'auth': await _token(), if (body) 'print': 'silent'},
    );
    final int status;
    final String text;
    try {
      final response = await _send(
        _calls,
        method,
        target,
        limit: timeout,
        body: body ? utf8.encode(plainJson(value)) : null,
      );
      status = response.statusCode;
      text = await const Utf8Decoder(allowMalformed: true)
          .bind(response.timeout(timeout))
          .join();
    } on TimeoutException {
      throw RtdbError('$method $path: ReadTimeout');
    } on IOException {
      throw RtdbError('$method $path: ConnectionError');
    }
    if (status >= 400) throw RtdbError('$method $path: HTTP $status');
    return text;
  }

  /// The value at [path] (null when absent).
  Future<Object?> get(String path) async {
    final text = await _call('GET', path);
    try {
      return jsonDecode(text);
    } on FormatException {
      throw RtdbError('GET $path: not JSON');
    }
  }

  /// Replaces [path] with [value] (a String is stored as a string leaf).
  Future<void> put(String path, Object? value) =>
      _call('PUT', path, value, true);

  /// Merges [value]'s children (keys may be nested `a/b` paths).
  Future<void> patch(String path, Map<String, Object?> value) =>
      _call('PATCH', path, value, true);

  /// Removes [path].
  Future<void> delete(String path) => _call('DELETE', path);

  /// The `(event, data)` blocks of ONE SSE connection to [path].
  ///
  /// Ends at EOF; the connection is closed however the listening stops.
  /// [RtdbError] when it could not open or dropped mid-read.
  @override
  Stream<(String, String)> stream(String path) async* {
    final target = Uri.parse(url(path))
        .replace(queryParameters: {'auth': await _token()});
    try {
      final response = await _send(
        _streams,
        'GET',
        target,
        limit: streamRead,
        accept: 'text/event-stream',
      );
      if (response.statusCode >= 400) {
        await response.drain<void>().timeout(streamRead);
        throw RtdbError('STREAM $path: HTTP ${response.statusCode}');
      }
      final lines = const LineSplitter().bind(
        const Utf8Decoder(allowMalformed: true)
            .bind(response.timeout(streamRead)),
      );
      var block = <String>[];
      await for (final line in lines) {
        if (line.isNotEmpty) {
          block.add(line);
        } else if (block.isNotEmpty) {
          yield parseBlock(block);
          block = [];
        }
      }
    } on TimeoutException {
      throw RtdbError('STREAM $path: ReadTimeout');
    } on IOException {
      throw RtdbError('STREAM $path: ConnectionError');
    }
  }
}
