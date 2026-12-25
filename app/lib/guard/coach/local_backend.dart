/// The Ollama transport of the coach (`leetcode_coach/local_backend.py`), and
/// the HTTP call and the errors that every model backend shares.
///
/// One answer per call and no streaming: the no-solution gate judges the
/// whole reply before any of it is shown. Ollama cuts a prompt longer than
/// `num_ctx` from the front, silently: the coaching rules would go first. So
/// the size is checked before the call and once more by what Ollama counted.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/claude_cli.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// Where Ollama listens.
const ollamaUrl = 'http://localhost:11434';

/// The instruct build. Plain `qwen3:30b-a3b` ignores `think: false` and
/// writes about 1000 tokens of reasoning before every reply (66 s a turn).
const ollamaModel = 'qwen3:30b-a3b-instruct-2507-q4_K_M';

/// The context Ollama is asked to keep, in tokens.
const ollamaContext = 16384;

/// The first call also loads about 18 GB into the graphics card.
const ollamaTimeout = Duration(seconds: 300);

/// A program that holds more than this many MiB on the card is likely a game.
const gpuHogMib = 2048;

/// Low on purpose: 4 is usual, and the estimate must trip before Ollama cuts.
const _charsPerToken = 3;

final _think = RegExp('<think>.*?</think>$pythonSpace*', dotAll: true);
final _lines = RegExp('\r\n|[\n-\r\x1c-\x1e\x85\u2028\u2029]');
final _digits = RegExp(r'^\d+$');

/// One message of a conversation: its `role` and its `content`.
typedef ChatMessage = Map<String, String>;

/// Sends a JSON body (null asks with GET) and gives the JSON answer.
typedef JsonCall = Future<Json> Function(
  String url,
  Json? payload,
  Duration timeout,
);

/// The time since some fixed moment.
typedef Clock = Duration Function();

final _running = Stopwatch()..start();

/// A clock that nobody can set (`time.monotonic`).
Duration monotonic() => _running.elapsed;

/// A model that cannot be reached or gave nothing usable (an `OSError`): the
/// next model may still answer.
class ModelDown implements Exception {
  /// The Python error class [kind] with its text.
  const new(this.kind, this.message);

  /// The gateway answered nothing usable (`GatewayError`).
  const new gateway(this.message) : kind = 'GatewayError';

  /// Python's name for the error: it stands in texts that are shown.
  final String kind;

  /// What went wrong.
  final String message;

  @override
  String toString() => message;
}

/// The conversation no longer fits the model: its rules would be cut off
/// (`ContextOverflowError`).
class ContextOverflow implements Exception {
  /// With the text that is shown.
  const new(this.message);

  /// What did not fit.
  final String message;

  @override
  String toString() => message;
}

/// One model reply, already without its thinking.
class LocalReply {
  /// The reply [text], by default one of Ollama.
  const new({
    required this.text,
    required this.seconds,
    required this.promptTokens,
    this.via = 'ollama',
    this.model = ollamaModel,
  });

  /// What the model said.
  final String text;

  /// How long it took.
  final double seconds;

  /// How long the prompt was, as the server counted.
  final int promptTokens;

  /// Who answered: `ollama` or `omniroute`.
  final String via;

  /// The model that answered.
  final String model;
}

/// [text] without `<think>` blocks, a dangling close and a dangling open.
String stripThink(String text) {
  var rest = text.replaceAll(_think, '');
  // A thinking build opens the block in its template.
  final close = rest.lastIndexOf('</think>');
  if (close >= 0) rest = rest.substring(close + '</think>'.length);
  return pythonStrip(rest.split('<think>').first);
}

/// POSTs [payload] as JSON to [url] (GET when it is null) and reads the JSON
/// object that comes back. The caller has checked that [url] is on this PC.
///
/// Throws [ModelDown] when there is no good answer within [timeout], and
/// [FormatException] when the answer is no JSON object. Never follows a
/// redirect: it could lead a prompt off this PC.
Future<Json> sendJson(
  String url,
  Json? payload,
  Duration timeout, {
  Map<String, String> headers = const {},
}) async {
  final client = HttpClient();
  try {
    final text = await _send(client, url, payload, headers).timeout(timeout);
    if (jsonDecode(text) case final Json answer) return answer;
    throw const FormatException('the model server sent no JSON object');
  } on TimeoutException {
    throw const ModelDown('TimeoutError', 'timed out');
  } on SocketException catch (error) {
    final why = switch (error.osError) {
      OSError(:final errorCode, :final message) =>
        '[Errno $errorCode] $message',
      _ => error.message,
    };
    throw ModelDown('URLError', '<urlopen error $why>');
  } on HttpException catch (error) {
    throw ModelDown('ConnectionError', error.message);
  } finally {
    client.close(force: true);
  }
}

Future<String> _send(
  HttpClient client,
  String url,
  Json? payload,
  Map<String, String> headers,
) async {
  final body = payload == null ? null : utf8.encode(plainJson(payload));
  final request = await client.openUrl(
    body == null ? 'GET' : 'POST',
    Uri.parse(url),
  );
  request
    ..followRedirects = false
    ..headers.set('Content-Type', 'application/json');
  headers.forEach(request.headers.set);
  if (body != null) {
    request
      ..contentLength = body.length
      ..add(body);
  }
  final response = await request.close();
  final HttpClientResponse(:statusCode, :reasonPhrase) = response;
  if (statusCode < 200 || statusCode >= 300) {
    throw ModelDown('HTTPError', 'HTTP Error $statusCode: $reasonPhrase');
  }
  return await utf8.decodeStream(response);
}

/// [sendJson] to Ollama and nowhere else.
Future<Json> ollamaJson(String url, Json? payload, Duration timeout) async {
  if (!url.startsWith('$ollamaUrl/')) {
    throw FormatException('refusing a non-Ollama URL: $url');
  }
  return await sendJson(url, payload, timeout);
}

/// More or less the most tokens [messages] can be, from their characters.
int estimateTokens(List<ChatMessage> messages) =>
    messages.fold(0, (sum, one) => sum + one['content']!.runes.length) ~/
    _charsPerToken;

/// Asks Ollama for the next message of the conversation (`chat`).
///
/// Throws [ContextOverflow] when the prompt does not fit its context, and
/// what [post] throws.
Future<LocalReply> askOllama(
  List<ChatMessage> messages, {
  JsonCall post = ollamaJson,
  Clock clock = monotonic,
  Duration timeout = ollamaTimeout,
}) async {
  if (estimateTokens(messages) >= ollamaContext) {
    throw const ContextOverflow(
      'conversation too long for num_ctx=$ollamaContext; start a new session',
    );
  }
  final start = clock();
  final data = await post('$ollamaUrl/api/chat', {
    'model': ollamaModel,
    'messages': messages,
    'stream': false,
    'think': false,
    // Free the graphics card soon after a session ends.
    'keep_alive': '5m',
    'options': {'num_ctx': ollamaContext, 'temperature': 0.4},
  }, timeout);
  final seconds = (clock() - start).inMicroseconds / 1e6;
  final tokens = tokenCount(data['prompt_eval_count']);
  if (tokens >= ollamaContext) {
    throw ContextOverflow(
      'Ollama evaluated $tokens prompt tokens >= num_ctx=$ollamaContext',
    );
  }
  return LocalReply(
    text: stripThink(contentOf(data['message'])),
    seconds: seconds,
    promptTokens: tokens,
  );
}

/// The tokens a server counted; 0 when it did not say.
int tokenCount(Object? value) => value is num ? value.toInt() : 0;

/// The text in the chat [message] of a server; empty when there is none.
String contentOf(Object? message) => switch (message) {
  {'content': final String text} => text,
  _ => '',
};

/// Whether [ollamaModel] is loaded: then a question costs nothing new.
Future<bool> modelLoaded({JsonCall post = ollamaJson}) async {
  final data = await post('$ollamaUrl/api/ps', null, const .new(seconds: 5));
  return switch (data['models']) {
    final List<Object?> models => models.any(
      (one) => one is Json && one['name'] == ollamaModel,
    ),
    _ => false,
  };
}

/// The programs besides Ollama that hold more than [gpuHogMib] on the card:
/// next to a game, the model would starve it or spill onto the processor.
Future<List<({String name, int mib})>> gpuHogs({
  ChildRunner run = runChild,
}) async {
  final done = await run('nvidia-smi', [
    '--query-compute-apps=process_name,used_memory',
    '--format=csv,noheader,nounits',
  ]);
  final hogs = <({String name, int mib})>[];
  for (final line in done.out.split(_lines)) {
    final comma = line.lastIndexOf(',');
    final name = comma < 0 ? '' : line.substring(0, comma);
    final digits = pythonStrip(line.substring(comma + 1));
    if (!_digits.hasMatch(digits)) continue;
    if (name.toLowerCase().contains('ollama')) continue;
    final mib = int.parse(digits);
    if (mib > gpuHogMib) hogs.add((name: pythonStrip(name), mib: mib));
  }
  return hogs;
}
