import 'dart:io';

import 'package:test/test.dart';

/// An AnkiConnect that answers as the recorded Python run did.
class Replay {
  /// Replays [calls], pairs of the body sent and the answer; a null answer
  /// is a refused connection.
  new(this.calls);

  /// What Python sent and got.
  final List<dynamic> calls;

  /// What Dart sent.
  final List<String> sent = [];

  /// The [calls] as an `AnkiSend`.
  Future<String> send(String body) async {
    final at = sent.length;
    sent.add(body);
    final pair = at < calls.length ? calls[at] as List<dynamic> : null;
    if (pair?[1] case final String answer) return answer;
    throw const SocketException('refused');
  }

  /// Fails unless exactly the recorded bodies were sent. Checked at the end:
  /// a failure inside `send` would be caught by the code under test.
  void check(String reason) => expect(sent, [
    for (final pair in calls) (pair as List<dynamic>)[0],
  ], reason: reason);
}
