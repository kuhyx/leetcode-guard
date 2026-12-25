/// The loopback doorbell: the browser just showed an Accepted verdict
/// (`_nudge_server.py`).
///
/// A ring is never evidence: no body is read and all it does is make the lock
/// ask LeetCode now. That is also why it needs no authentication.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/loopback_listener.dart';

/// 8770 is screen-locker, 8771 the status API.
const int nudgePort = 8772;

/// The only path that rings.
const String nudgePath = '/nudge';

const _cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST',
  'Access-Control-Allow-Private-Network': 'true',
};

/// The listener; it runs only while a lock is up.
class NudgeServer {
  /// Prepares without binding; [onNudge] is called on every ring.
  new(this.onNudge, {int port = nudgePort})
    : _listener = LoopbackListener(
        port,
        serverName: 'leetcode-guard-nudge',
        failure:
            'cannot listen for browser nudges; solves will be noticed by the '
            'regular poll only',
      );

  /// What a ring does.
  final void Function() onNudge;

  final LoopbackListener _listener;

  /// The bound port, or null when not listening.
  int? get port => _listener.port;

  /// Binds and serves; false when the port is taken, which is survived.
  Future<bool> start() => _listener.start(_handle);

  /// Closes the port. Safe to call again.
  Future<void> stop() => _listener.stop();

  Future<int?> _handle(HttpRequest request) async {
    // OPTIONS is the preflight of a page-side caller.
    if (request.method != 'POST' && request.method != 'OPTIONS') {
      return HttpStatus.notImplemented;
    }
    _cors.forEach(
      (name, value) =>
          request.response.headers.set(name, value, preserveHeaderCase: true),
    );
    if (request.method == 'POST') {
      if ('${request.uri}' != nudgePath) return HttpStatus.notFound;
      onNudge();
    }
    return HttpStatus.noContent;
  }
}
