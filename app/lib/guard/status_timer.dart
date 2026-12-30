/// Whether systemd will fire the gate.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';

/// Read out only: no timer state could be asked for.
const kNoSystemctlSemantics = 'systemctl unavailable';

const _unit = 'leetcode-guard.timer';

/// Runs `systemctl --user` with the arguments and gives what it printed; null
/// when it could not be asked.
typedef Systemctl = Future<String?> Function(List<String> arguments);

/// What systemd says of the gate's timer.
class TimerStatus {
  /// The answer as the status panel shows it.
  const new({
    required this.enabled,
    required this.nextFire,
    required this.detail,
  });

  /// Whether the timer is armed.
  final bool enabled;

  /// When it next fires, or `unknown` or `not scheduled`.
  final String nextFire;

  /// systemd's own word for the state, or why there is none.
  final String detail;
}

/// Asks systemd whether the timer is armed and when it next fires.
Future<TimerStatus> gatherTimer({Systemctl run = runSystemctl}) async {
  final enabled = await run(['is-enabled', _unit]);
  final shown = await run(['show', _unit, '-p', 'NextElapseUSecRealtime']);
  if (enabled == null || shown == null) {
    return const TimerStatus(
      enabled: false,
      nextFire: 'unknown',
      detail: kNoSystemctlSemantics,
    );
  }
  // `name=value`, the value already formatted.
  final line = shown.trim();
  final equals = line.indexOf('=');
  final next = equals < 0 ? '' : line.substring(equals + 1).trim();
  final word = enabled.trim();
  return TimerStatus(
    enabled: word == 'enabled',
    nextFire: next.isEmpty ? 'not scheduled' : next,
    detail: word.isEmpty ? 'unknown' : word,
  );
}

/// The [Systemctl] of this PC. The exit code does not matter: `is-enabled`
/// answers a disabled unit with a failure.
Future<String?> runSystemctl(
  List<String> arguments, {
  String program = '/usr/bin/systemctl',
  Duration timeout = const Duration(seconds: 5),
}) async {
  try {
    final process = await Process.start(program, ['--user', ...arguments]);
    final printed = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    unawaited(process.stderr.drain<void>());
    try {
      await process.exitCode.timeout(timeout);
    } on TimeoutException catch (error) {
      process.kill(ProcessSignal.sigkill);
      guardLog('could not query systemd: $error');
      return null;
    }
    return await printed;
  } on ProcessException catch (error) {
    guardLog('could not query systemd: $error');
    return null;
  }
}
