/// RTDB streaming: Server-Sent Events, reconnected until told to stop
/// (`leetcode_coach/relay/sse.py`).
///
/// Each (re)connect starts with a `put` of the whole node at `/`, so a
/// consumer that applies `put`/`patch` events is correct again after any drop.
/// `auth_revoked` (the id token expired) reconnects at once; a network error,
/// an HTTP error, a bad payload or a connection that closes before saying
/// anything backs off 1-30 s; `cancel` (the rules now refuse the path) is
/// fatal. The stop signal is checked between events; `Rtdb.close` ends a quiet
/// stream at once.
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:leetcode_guard/guard/coach/relay_stop.dart';
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;

/// The pauses after one, two, ... failed connections.
const List<double> sseBackoffS = [1, 2, 5, 10, 30];

/// One `put`/`patch` event: where it applies and the new data.
class Event {
  /// An event.
  const new(this.kind, this.path, this.data);

  /// `put` or `patch`.
  final String kind;

  /// Below the streamed node.
  final String path;

  /// The new value.
  final Object? data;
}

/// RTDB cancelled the stream (rules refuse the path): not retried.
class StreamCancelledError extends RtdbError {
  /// Why.
  const new(super.message);
}

/// What [listen] needs of [Rtdb].
abstract interface class Streams {
  /// The raw blocks of one connection.
  Stream<(String, String)> stream(String path);
}

Event _event(String kind, String raw) {
  final payload = jsonDecode(raw);
  if (payload is! Map<String, Object?>) {
    throw FormatException('a $kind payload is not an object');
  }
  final path = payload.containsKey('path') ? payload['path'] : '/';
  return Event(kind, '${path ?? 'None'}', payload['data']);
}

/// Every event at [path] across reconnects, until [stop] is set.
Stream<Event> listen(
  Streams rtdb,
  String path,
  StopSignal stop, {
  Future<void> Function(double seconds)? sleep,
}) async* {
  final pause = sleep ?? (s) => stop.wait(durationOfSeconds(s));
  var failures = 0;
  while (!stop.isSet) {
    // Whether the connection proved itself: an event, or a clean revocation.
    var good = false;
    var reason = 'closed before any event';
    try {
      await for (final (kind, raw) in rtdb.stream(path)) {
        if (kind == 'put' || kind == 'patch') {
          final event = _event(kind, raw);
          good = true;
          yield event;
        } else if (kind == 'auth_revoked') {
          guardLog('stream $path: token expired, reconnecting');
          good = true;
          break;
        } else if (kind == 'cancel') {
          throw StreamCancelledError('stream $path cancelled by the server');
        }
        if (stop.isSet) break;
      }
      if (good) {
        failures = 0;
        continue;
      }
    } on StreamCancelledError {
      rethrow;
    } on RtdbError catch (error) {
      reason = error.message;
      guardLog('stream $path dropped: $reason');
    } on FormatException catch (error) {
      reason = error.message;
      guardLog('stream $path dropped: $reason');
    }
    if (good) failures = 0;
    if (stop.isSet) return;
    final delay = sseBackoffS[failures.clamp(0, sseBackoffS.length - 1)];
    failures++;
    guardLog('stream $path: $reason; retry in ${delay.round()}s');
    await pause(delay);
  }
}
