/// A small HTTP server on the loopback, shared by the heartbeat listener and
/// the nudge bell (`_loopback_listener.py`).
library;

import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';

/// Looks at one request and gives the status to answer with, after setting any
/// header on its response; null hangs up without an answer.
typedef RequestHandler = Future<int?> Function(HttpRequest request);

/// Binds, serves and stops; a taken port is logged, not thrown.
class LoopbackListener {
  /// Prepares without binding. Port 0 picks a free one. [serverName] is the
  /// `Server` header and [failure] the warning for a bind that failed.
  new(this._wanted, {required this.serverName, required this.failure});

  final int _wanted;

  /// The `Server` header of every answer.
  final String serverName;

  /// What is logged when the port cannot be bound.
  final String failure;

  HttpServer? _server;

  /// The bound port, or null when not listening.
  int? get port => _server?.port;

  /// Binds and serves in the background; false when the bind failed.
  Future<bool> start(RequestHandler handle) async {
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, _wanted);
    } on SocketException catch (error) {
      guardLog('$failure (127.0.0.1:$_wanted): $error');
      return false;
    }
    server
      ..serverHeader = serverName
      ..idleTimeout = const Duration(seconds: 5)
      ..defaultResponseHeaders.clear()
      // A failed accept must not end the host process.
      ..handleError((Object e) => guardLog('$serverName: $e'))
          .listen((request) => _serve(request, handle));
    _server = server;
    return true;
  }

  Future<void> _serve(HttpRequest request, RequestHandler handle) async {
    try {
      final status = await handle(request);
      if (status == null) return await _hangUp(request);
      final response = request.response
        ..statusCode = status
        ..persistentConnection = false
        ..contentLength = 0;
      // Detached so that the connection closes now, as in Python: `close()`
      // would first wait for a body nobody is going to read.
      final socket = await response.detachSocket();
      await socket.close();
      socket.destroy();
    } on Object catch (error) {
      // As in Python: one bad request drops its connection and nothing else.
      guardLog('$serverName: request failed: $error');
      await _hangUp(request);
    }
  }

  Future<void> _hangUp(HttpRequest request) async {
    final socket = await request.response.detachSocket(writeHeaders: false);
    socket.destroy();
  }

  /// Closes the port. Safe to call again.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close();
  }
}
