/// The coach's models once Claude is out (`leetcode_coach/free_chain.py`):
/// OmniRoute, then Ollama.
///
/// A model that is down, answers nothing or cannot hold the prompt hands over
/// to the next one. The error of the last one goes to the caller.
library;

import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/omniroute_backend.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// One model of the chain.
typedef Rung = Future<LocalReply> Function(
  List<ChatMessage> messages, {
  Duration timeout,
});

const _shortest = Duration(seconds: 1);

/// The first reply that comes back (`chat`); [onFallback] hears each model
/// that was passed over.
///
/// [timeout] bounds the whole chain: a model gets what the ones before it
/// left, so the relay's cap per request still holds.
Future<LocalReply> askFree(
  List<ChatMessage> messages, {
  Duration timeout = gatewayTimeout,
  List<Rung> rungs = const [askGateway, askOllama],
  void Function(String why)? onFallback,
  Clock clock = monotonic,
}) async {
  final deadline = clock() + timeout;
  Duration left() {
    final left = deadline - clock();
    if (left >= _shortest) return left;
    throw const ModelDown('TimeoutError', 'no time left for another model');
  }

  void skip(String kind, Object error) {
    final why = 'omniroute failed ($kind: $error); next model';
    guardLog(why);
    onFallback?.call(why);
  }

  for (final rung in rungs.take(rungs.length - 1)) {
    try {
      return await rung(messages, timeout: left());
    } on ModelDown catch (error) {
      skip(error.kind, error);
    } on ContextOverflow catch (error) {
      skip('ContextOverflowError', error);
    }
  }
  return await rungs.last(messages, timeout: left());
}
