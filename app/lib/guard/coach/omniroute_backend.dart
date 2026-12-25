/// The OmniRoute transport of the coach (`leetcode_coach/omniroute_backend.py`):
/// the free models, once the Claude plan is spent.
///
/// The gateway runs on this PC and any other address is refused: the free
/// providers behind it log their prompts, so nothing but the problem and the
/// attempts at it goes there. An empty answer is an error, so that the next
/// model is asked instead of showing nothing.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// Where the gateway listens.
const gatewayDefaultUrl = 'http://127.0.0.1:20128';

/// Replaces [gatewayDefaultUrl]: a test's fake gateway, or a dead port.
const gatewayUrlVariable = 'LEETCODE_OMNIROUTE_URL';

/// The chain of free models that is asked for.
const gatewayModel = 'free-best';

/// The prompt limit of that chain; a longer prompt is cut silently.
const gatewayContext = 32768;

/// How long the gateway may take.
const gatewayTimeout = Duration(seconds: 120);

const _loopback = {'127.0.0.1', 'localhost', '::1'};

/// What no HTTP header may hold. Dart's own error would print the key.
final _notHeader = RegExp('[^\t -~\xa0-\xff]');

/// The base address of the gateway, looked up per call.
String gatewayUrl([Map<String, String>? environment]) {
  final set = (environment ?? Platform.environment)[gatewayUrlVariable] ?? '';
  return set.isEmpty ? gatewayDefaultUrl : set;
}

/// Where the user's gateway key is.
String gatewayKeyFile([Map<String, String>? environment]) =>
    '${GuardFiles.real(environment).home}/.config/omniroute/api_key';

/// The key in [path]; it must never be printed or logged.
String readGatewayKey(String path) {
  final String key;
  try {
    key = pythonStrip(readText(path));
  } on FileSystemException catch (error) {
    final why = error.osError;
    throw ModelDown.gateway(
      'OmniRoute key unreadable: [Errno ${why?.errorCode}] ${why?.message}: '
      '${pythonRepr(path)}',
    );
  }
  if (_notHeader.hasMatch(key)) {
    throw const ModelDown.gateway('OmniRoute key unreadable: not one line');
  }
  return key;
}

/// POSTs [payload] with the key in [keyFile] to the gateway on this PC.
///
/// Throws [FormatException] for any other address, before the key is read.
Future<Json> gatewayJson(
  String url,
  Json? payload,
  Duration timeout, {
  String? keyFile,
}) async {
  final host = Uri.tryParse(url)?.host;
  if (!url.startsWith('http://') || !_loopback.contains(host)) {
    throw FormatException('refusing a non-loopback gateway URL: $url');
  }
  final key = readGatewayKey(keyFile ?? gatewayKeyFile());
  return await sendJson(
    url,
    payload,
    timeout,
    headers: {'Authorization': 'Bearer $key'},
  );
}

/// Asks [gatewayModel] for the next message of the conversation (`chat`).
///
/// Throws [ContextOverflow] when the prompt is too long, [ModelDown] when no
/// text came back, and what [post] throws.
Future<LocalReply> askGateway(
  List<ChatMessage> messages, {
  JsonCall post = gatewayJson,
  Clock clock = monotonic,
  Duration timeout = gatewayTimeout,
  Map<String, String>? environment,
}) async {
  if (estimateTokens(messages) >= gatewayContext) {
    throw const ContextOverflow(
      'conversation too long for the gateway ($gatewayContext tokens)',
    );
  }
  final start = clock();
  final data = await post('${gatewayUrl(environment)}/v1/chat/completions', {
    'model': gatewayModel,
    'messages': messages,
    'stream': false,
    // Thinking models spend a small budget on thoughts and return nothing.
    'max_tokens': 4000,
    'temperature': 0.4,
  }, timeout);
  final text = stripThink(switch (data['choices']) {
    [{'message': final message}, ...] => contentOf(message),
    _ => '',
  });
  if (text.isEmpty) {
    throw const ModelDown.gateway('$gatewayModel answered no text');
  }
  return LocalReply(
    text: text,
    seconds: (clock() - start).inMicroseconds / 1e6,
    promptTokens: switch (data['usage']) {
      {'prompt_tokens': final count} => tokenCount(count),
      _ => 0,
    },
    via: 'omniroute',
    model: switch (data['model']) {
      final String name when name.isNotEmpty => name,
      _ => gatewayModel,
    },
  );
}
