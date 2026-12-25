/// The loopback listener for the browser extension's problem-tab heartbeat
/// (`_attempt_server.py`).
///
/// `POST /beat` with `{"slug": ..., "tab": ...}` lands in `attempts.json`.
/// Display only: nothing that decides may read it. Any web page can reach a
/// loopback port, so an `Origin` other than an extension's is refused, no CORS
/// header is ever sent, the body is capped and the slug must be in the pool.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/attempt_model.dart';
import 'package:leetcode_guard/guard/attempt_slugs.dart';
import 'package:leetcode_guard/guard/attempt_store.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/loopback_listener.dart';

/// 8771 is the status API, 8772 the lock's nudge bell.
const int attemptPort = 8782;

/// The only path served.
const String beatPath = '/beat';

/// The longest body read, in bytes.
const int maxBeatBody = 256;

const _extensionOrigin = 'chrome-extension://';
const _refusedMethods = {'GET', 'HEAD', 'PUT', 'DELETE', 'PATCH', 'OPTIONS'};
final RegExp _slug = RegExp(r'^[a-z0-9-]{1,100}$');
final RegExp _length = RegExp(r'^[0-9]{1,10}$');

/// `(slug, tab)` from a body, or null if it is not exactly that.
(String, String)? _parseBeat(List<int> body) {
  final Object? payload;
  try {
    payload = jsonDecode(utf8.decode(body));
  } on FormatException catch (error) {
    guardLog('heartbeat refused: the body is not valid JSON: ${error.message}');
    return null;
  }
  if (payload case {'slug': final String slug, 'tab': final String tab}
      when _slug.hasMatch(slug) && attemptTabs.contains(tab)) {
    return (slug, tab);
  }
  return null;
}

/// The `/beat` listener.
class AttemptServer {
  /// Prepares without binding. Port 0 picks a free one; [clock] is the only
  /// source of a beat's time; a body not complete within [stall] is dropped.
  new(
    this.files, {
    int port = attemptPort,
    this.clock = DateTime.now,
    this.stall = const Duration(seconds: 5),
  }) : _slugs = SlugIndex(files.pool),
       _listener = LoopbackListener(
         port,
         serverName: 'leetcode-guard-attempts',
         failure:
             'cannot listen for attempt heartbeats; problem-tab time will not '
             'be measured',
       );

  /// Where the pool is read and the beats are written.
  final GuardFiles files;

  /// The server's clock.
  final DateTime Function() clock;

  /// How long a client may take to send its body.
  final Duration stall;

  final SlugIndex _slugs;
  final LoopbackListener _listener;

  /// Whether the port is bound.
  bool get up => _listener.port != null;

  /// The bound port, or null when not listening.
  int? get port => _listener.port;

  /// Binds and serves; false when the port is taken, which is survived.
  Future<bool> start() => _listener.start(_handle);

  /// Closes the port. Safe to call again.
  Future<void> stop() => _listener.stop();

  /// Every refusal comes before any write.
  Future<int?> _handle(HttpRequest request) async {
    if (request.method != 'POST') {
      if (!_refusedMethods.contains(request.method)) {
        return HttpStatus.notImplemented;
      }
      request.response.headers.set(HttpHeaders.allowHeader, 'POST');
      return HttpStatus.methodNotAllowed;
    }
    if ('${request.uri}' != beatPath) return HttpStatus.notFound;
    final origin = request.headers['origin']?.first;
    if (origin != null && !origin.startsWith(_extensionOrigin)) {
      return HttpStatus.forbidden;
    }
    final length = request.headers[HttpHeaders.contentLengthHeader]?.first;
    if (length == null) return HttpStatus.lengthRequired;
    if (!_length.hasMatch(length)) return HttpStatus.badRequest;
    if (int.parse(length) > maxBeatBody) {
      return HttpStatus.requestEntityTooLarge;
    }
    final List<int> body;
    try {
      body = await request.expand((chunk) => chunk).toList().timeout(stall);
    } on TimeoutException catch (error) {
      guardLog('heartbeat dropped: the body did not arrive: $error');
      return null;
    } on HttpException catch (error) {
      guardLog('heartbeat refused: the body was cut short: ${error.message}');
      return HttpStatus.badRequest;
    }
    final beat = _parseBeat(body);
    if (beat == null) return HttpStatus.badRequest;
    final (slug, tab) = beat;
    final known = _slugs.current();
    if (known == null) return HttpStatus.serviceUnavailable;
    if (!known.contains(slug)) return HttpStatus.notFound;
    final outcome = await AttemptStore.of(files)
        .addBeat(slug, tab, now: clock());
    return outcome == WriteOutcome.failed
        ? HttpStatus.serviceUnavailable
        : HttpStatus.noContent;
  }
}
