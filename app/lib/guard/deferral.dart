/// The two reasons not to lock on this run: a kept morning session and a
/// night lockdown that has started (`_morning_session.py`,
/// `_night_lockdown.py`, and the parts of gatelock they use).
///
/// Neither writes to the ledger, so the next run decides again.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Where the night lockdown writes when it last locked.
const nightLockdownStamp = '/var/lib/night-lockdown/locked_at_epoch';

final _instant = RegExp(
  r'^\d{4}-\d\d-\d\dT(\d\d:\d\d)(:\d\d(\.\d+)?)?(Z|[+-]\d\d:\d\d)$',
);

String _two(int number) => '$number'.padLeft(2, '0');

bool _sameDay(DateTime one, DateTime other) =>
    (one.year, one.month, one.day) == (other.year, other.month, other.day);

/// Why the morning session at [path] means no lock at [clock]'s time; null
/// when it does not.
///
/// The PC may have started seconds ago. In the morning this waits up to three
/// minutes for wake-alarm to write today's file, when [wait] is set.
Future<String?> deferForMorning(
  String path, {
  required HmacKey? key,
  required DateTime Function() clock,
  bool wait = false,
  Future<void> Function(Duration) sleep = Future<void>.delayed,
}) async {
  const pause = Duration(seconds: 5);
  const longest = Duration(minutes: 3);
  var now = clock().toLocal();
  var entry = _today(path, key, now);
  var waited = Duration.zero;
  while (entry == null &&
      wait &&
      now.hour >= 5 &&
      now.hour < 11 &&
      waited < longest) {
    await sleep(pause);
    waited += pause;
    now = clock().toLocal();
    entry = _today(path, key, now);
  }
  if (entry == null) {
    if (waited > Duration.zero) {
      guardLog(
        'No morning session for today after ${waited.inSeconds}s; is '
        'wake-alarm-session.timer running?',
      );
    }
    return null;
  }
  final until = entry['exempt_until'];
  if (until is! String) return null;
  // Without a zone nobody knows which moment was signed.
  final match = _instant.firstMatch(until);
  if (match == null) {
    guardLog("Morning session exempt_until unreadable: '$until'");
    return null;
  }
  if (!now.isBefore(DateTime.parse(until))) return null;
  final outcome = entry['outcome'] ?? 'None';
  return 'morning session $outcome, no gate until ${match[1]}';
}

Json? _today(String path, HmacKey? key, DateTime now) {
  final entry = readJsonObject(path);
  if (entry == null) return null;
  if (key == null || !key.verify(entry)) {
    guardLog('Morning session file is not a signed object');
    return null;
  }
  final day = '${now.year}-${_two(now.month)}-${_two(now.day)}';
  return entry['date'] == day ? entry : null;
}

/// Why the night lockdown means no lock at [now]: it locked today after noon.
/// Null when it did not, or when [path] cannot be read.
String? deferForNight(DateTime now, {String path = nightLockdownStamp}) {
  final file = File(path);
  if (!file.existsSync()) return null;
  final int seconds;
  try {
    seconds = int.parse(file.readAsStringSync().trim());
  } on Exception catch (error) {
    guardLog('cannot use the night lockdown stamp $path: $error');
    return null;
  }
  final locked = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  if (!_sameDay(locked, now.toLocal()) || locked.hour < 12) return null;
  if (locked.isAfter(now)) {
    guardLog('the night lockdown stamp $path is in the future; ignored');
    return null;
  }
  return 'night lockdown already locked tonight at '
      '${_two(locked.hour)}:${_two(locked.minute)}; '
      'the gate does not re-arm after it';
}
