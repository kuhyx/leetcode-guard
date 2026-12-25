/// Whether a LeetCode problem was solved today, for other programs
/// (`solved_today.py`, `_solved_today_scan.py`).
///
/// Only verified rows count, and a solve belongs to the day it was submitted,
/// not the day it was noticed. "Cannot check" is never "not solved".
/// `DOCS-solved-today-consumers.md` says what the other programs do with it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// The answer, and whether it can be believed.
class SolvedToday {
  /// An answer from a ledger that could be read.
  const new({
    required this.count,
    required this.reason,
    this.settledByCredit = false,
  }) : checked = true;

  /// "Could not look": nothing else here means anything.
  const new unchecked(this.reason)
    : checked = false,
      count = 0,
      settledByCredit = false;

  /// Whether the ledger could be read and verified.
  final bool checked;

  /// How many accepted answers were submitted today.
  final int count;

  /// A sentence, for logs.
  final String reason;

  /// Whether today's charge was paid from verified credits, which earns the
  /// bonus like a solve.
  final bool settledByCredit;

  /// Whether at least one answer was submitted today.
  bool get solved => count > 0;
}

/// Reads the ledger at [ledgerPath] as of [now]. Never throws.
SolvedToday solvedToday({
  required DateTime now,
  required String ledgerPath,
  String keyPath = defaultKeyPath,
}) {
  final key = _usableKey(keyPath);
  if (key == null) {
    return SolvedToday.unchecked('integrity key at $keyPath is unreadable');
  }
  final Object? raw;
  try {
    raw = jsonDecode(utf8.decode(File(ledgerPath).readAsBytesSync()));
  } on FileSystemException catch (error) {
    // Worded as Python's `OSError`: the status API publishes this sentence.
    final why = error.osError;
    return _unreadable(
      'cannot read the ledger at $ledgerPath: '
      "[Errno ${why?.errorCode}] ${why?.message}: '$ledgerPath'",
    );
  } on FormatException catch (error) {
    return _unreadable('ledger at $ledgerPath is not valid JSON: $error');
  }
  if (raw case {'entries': final List<Object?> rows}) {
    return _scan(rows, now.toLocal(), key);
  }
  return _unreadable('ledger at $ledgerPath has no entries array');
}

SolvedToday _unreadable(String reason) {
  guardLog(reason);
  return SolvedToday.unchecked(reason);
}

/// The key, unless it cannot be read or is blank: nothing can be verified then.
HmacKey? _usableKey(String path) {
  try {
    final bytes = File(path).readAsBytesSync();
    final blank = bytes.every((b) => b == 32 || (b >= 9 && b <= 13));
    return blank ? null : HmacKey(bytes);
  } on FileSystemException catch (error) {
    guardLog('cannot read the integrity key at $path: $error');
    return null;
  }
}

SolvedToday _scan(List<Object?> rows, DateTime now, HmacKey key) {
  final sinceMidnight = Duration(
    hours: now.hour,
    minutes: now.minute,
    seconds: now.second,
    milliseconds: now.millisecond,
    microseconds: now.microsecond,
  );
  final end = now.microsecondsSinceEpoch / 1e6;
  final start = now.subtract(sinceMidnight).microsecondsSinceEpoch / 1e6;
  final today = Day.local(now).key;

  var count = 0;
  var forged = 0;
  var settled = false;
  for (final row in rows) {
    if (row is! Map<String, Object?>) continue;
    final kind = row['kind'];
    if (kind != Kind.credit && kind != Kind.charge) continue;
    if (!key.verify(row)) {
      forged++;
      continue;
    }
    final detail = row['detail'];
    if (kind == Kind.charge) {
      if (detail case {'source': Source.leetcode} when row['day'] == today) {
        settled = true;
      }
      continue;
    }
    final at = _submitted(row['entry_id'], detail);
    // Without a submission time the harvest day stands in: it is late at
    // worst, so it can miss a solve but never invent one.
    if (at == null ? row['day'] == today : start <= at && at <= end) count++;
  }
  if (forged > 0) {
    guardLog('$forged ledger row(s) failed their signature check: ignored');
  }
  final plural = count == 1 ? '' : 's';
  return SolvedToday(
    count: count,
    reason: count > 0
        ? '$count accepted submission$plural today'
        : 'no accepted submission recorded today',
    settledByCredit: settled,
  );
}

/// What Python's `float()` takes, without the white space around it.
final _number = RegExp(
  r'^[+-]?((\d+(_\d+)*(\.(\d+(_\d+)*)?)?|\.\d+(_\d+)*)(e[+-]?\d+(_\d+)*)?'
  r'|inf(inity)?|nan)$',
  caseSensitive: false,
);

/// When the answer was submitted, in Unix seconds; null when nothing says.
double? _submitted(Object? id, Object? detail) {
  final raw = detail is Map ? detail['submitted_at'] : null;
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();
  final text = raw is String ? raw.trim() : '';
  if (_number.hasMatch(text)) {
    final plain = text.replaceAll('_', '').toLowerCase();
    // Dart spells the two words out in one way only.
    if (plain.endsWith('nan')) return double.nan;
    if (plain.contains('inf')) {
      return plain.startsWith('-') ? -double.infinity : double.infinity;
    }
    return double.parse(plain);
  }
  guardLog(
    'credit $id has an unparsable submitted_at ($raw) -- falling back to its '
    'day key',
  );
  return null;
}
