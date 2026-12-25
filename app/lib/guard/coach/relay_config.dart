/// Where the relay keeps its files, its test seams
/// (`leetcode_coach/relay/config.py`) and the one error a request handler
/// raises (`leetcode_coach/relay/errors.py`).
library;

import 'dart:io';

import 'package:leetcode_guard/guard/sync_records.dart' show pythonStrip;

/// The variable that moves the relay's folder.
const relayDirEnv = 'LEETCODE_COACH_RELAY_DIR';

/// The variable that moves the loopback port.
const relayPortEnv = 'LEETCODE_COACH_RELAY_PORT';

/// The variable that names a database without Firebase sign-in.
const relayRtdbEnv = 'LEETCODE_COACH_RTDB_URL';

/// The variable that makes step 5 only validate its cards.
const relayCardsDryRunEnv = 'LEETCODE_COACH_CARDS_DRY_RUN';

/// The relay listens here only.
const relayHost = '127.0.0.1';

/// The port without [relayPortEnv].
const relayDefaultPort = 8777;

/// The crdt_sync app the relay signs in as (its own token cache).
const relayAppName = 'leetcode_coach_relay';

final _int = RegExp(r'^[+-]?[0-9]+(_[0-9]+)*$');

Map<String, String> _env(Map<String, String>? environment) =>
    environment ?? Platform.environment;

/// `~/.local/share/leetcode-coach/relay` unless [relayDirEnv] is set.
String relayStateDir([Map<String, String>? environment]) {
  final env = _env(environment);
  final override = env[relayDirEnv];
  return override != null && override.isNotEmpty
      ? override
      : '${env['HOME']}/.local/share/leetcode-coach/relay';
}

/// The loopback port; [FormatException] when [relayPortEnv] is no number.
int relayPort([Map<String, String>? environment]) {
  final text = _env(environment)[relayPortEnv];
  if (text == null || text.isEmpty) return relayDefaultPort;
  final number = pythonStrip(text);
  if (!_int.hasMatch(number)) {
    throw FormatException('$relayPortEnv is not a number', text);
  }
  return int.parse(number.replaceAll('_', ''));
}

/// A database URL that skips Firebase sign-in (the fake RTDB), if set.
String? relayRtdbUrl([Map<String, String>? environment]) {
  final url = _env(environment)[relayRtdbEnv];
  return url == null || url.isEmpty ? null : url;
}

/// Whether step 5 only validates its cards (the live smoke run).
bool cardsDryRun([Map<String, String>? environment]) =>
    _env(environment)[relayCardsDryRunEnv] == '1';

/// Wall-clock unix milliseconds.
int nowMs() => DateTime.now().millisecondsSinceEpoch;

/// Answer the request with [code]; the message is shown to kuhy.
class CoachError implements Exception {
  /// Keeps the result fields (the error codes of contract section 2).
  const new(
    this.message, {
    required this.code,
    this.retry = false,
    this.extra = const {},
  });

  /// The line shown to kuhy.
  final String message;

  /// The error code of the result.
  final String code;

  /// Whether kuhy may send the request again.
  final bool retry;

  /// Further fields of the result.
  final Map<String, Object?> extra;

  @override
  String toString() => message;
}
