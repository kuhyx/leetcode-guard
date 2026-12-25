/// `--evening`: this gate as one rung of the evening chain (`_evening.py`).
///
/// Paid means a signed `charge` row from LeetCode for today, the row the
/// shutdown ladder pays for: a day settled by the escape hatch or an outage
/// still shows the window. Whatever cannot be read counts as unpaid.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/exit_codes.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// How long to wait for the display; the chain allows at most 10 s.
const xWaitTimeout = Duration(seconds: 10);

/// No window could be shown, so nothing was decided: the chain must stop.
const exitNoX = 3;

/// The user ended the evening (`gatelock.evening_chain`).
const exitEndEvening = 10;

/// The break-glass line for the evening lock: the gate runs as a child of
/// this unit, so stopping the daytime one would leave it up.
const eveningStopCommand = 'systemctl --user stop evening-gates.service';

/// Waits for an X server, and says whether one came. No time: one look; null:
/// for as long as it takes.
typedef XWait = Future<bool> Function(Duration? timeout);

/// Today's answer from the ledger; null when it could not be checked.
bool? _paidToday(String ledgerPath, String keyFile, DateTime now) {
  try {
    final bytes = File(keyFile).readAsBytesSync();
    // Nothing but white space is no key.
    if (bytes.every((byte) => byte == 32 || (byte >= 9 && byte <= 13))) {
      guardLog('integrity key at $keyFile is empty');
      return null;
    }
    final root = jsonDecode(File(ledgerPath).readAsStringSync());
    if (root case {'entries': final List<Object?> rows}) {
      final key = HmacKey(bytes);
      final here = now.toLocal();
      String two(int n) => '$n'.padLeft(2, '0');
      final day = '${here.year}-${two(here.month)}-${two(here.day)}';
      return rows.any(
        (row) =>
            row is Map<String, Object?> &&
            row['kind'] == 'charge' &&
            row['day'] == day &&
            row['detail'] is Map &&
            (row['detail']! as Map)['source'] == 'leetcode' &&
            key.verify(row),
      );
    }
    guardLog('ledger at $ledgerPath has no entries array');
  } on FileSystemException catch (error) {
    guardLog('cannot read the ledger or its key: $error');
  } on FormatException catch (error) {
    guardLog('ledger at $ledgerPath is not valid JSON: $error');
  }
  return null;
}

/// Whether today's LeetCode rung is verifiably paid. Unreadable means no.
bool eveningPaid(
  String ledgerPath, {
  String keyFile = defaultKeyPath,
  DateTime? now,
}) {
  final paid = _paidToday(ledgerPath, keyFile, now ?? DateTime.now());
  if (paid == null) guardLog('evening: could not check $ledgerPath; unpaid');
  return paid ?? false;
}

/// The exit code when the evening run ends before any window, else null. A
/// paid rung does not wait for X.
Future<int?> eveningPreflight(
  String ledgerPath, {
  required XWait waitForX,
  String keyFile = defaultKeyPath,
  DateTime? now,
  StringSink? out,
  StringSink? err,
}) async {
  if (eveningPaid(ledgerPath, keyFile: keyFile, now: now)) {
    (out ?? stdout).write("evening: today's leetcode rung is already paid\n");
    return exitOk;
  }
  if (!await waitForX(xWaitTimeout)) {
    (err ?? stderr).write(
      'evening: no X server within ${xWaitTimeout.inSeconds} s\n',
    );
    return exitNoX;
  }
  return null;
}

/// The exit code when another run holds the instance lock: 0 only if paid.
int busyExit(
  String ledgerPath, {
  String keyFile = defaultKeyPath,
  DateTime? now,
  StringSink? err,
}) {
  if (eveningPaid(ledgerPath, keyFile: keyFile, now: now)) return exitOk;
  (err ?? stderr).write(
    'evening: another leetcode-guard run holds the instance lock\n',
  );
  return exitNoX;
}
