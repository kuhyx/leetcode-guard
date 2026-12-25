/// The rationed way out of a lock: gatelock's `_escape.py`, with the limits of
/// the guard's own hatch (`_escape_flow.py`).
///
/// A few uses per week, month and quarter, then the hatch is gone. Each use in
/// the last 30 days doubles the wait, costs a written reason, and is signed.
library;

import 'dart:io';
import 'dart:math';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// How hard one way out is to use.
class EscapePolicy {
  /// The limits all lockers share, unless told otherwise.
  const new({
    required this.name,
    this.perWeek = 1,
    this.perMonth = 3,
    this.perQuarter = 10,
    this.lockoutSeconds = 120,
  });

  /// The policy's name in the written history.
  final String name;

  /// Uses in 7 days.
  final int perWeek;

  /// Uses in 30 days.
  final int perMonth;

  /// Uses in 90 days.
  final int perQuarter;

  /// The wait before the first use.
  final int lockoutSeconds;

  /// How long the written reason must be.
  static const reasonLength = 120;

  /// How many old reasons are shown again.
  static const shownReasons = 10;
}

/// The guard's own way out, for a day on which solving does not happen.
const guardEscape = EscapePolicy(name: 'cannot-grind');

/// LeetCode has to be out of reach this long before the hatch opens for it.
const unverifiableHatchSeconds = 180;

/// How long the lock is up before it offers the hatch: from the first second.
/// The budget makes it hard to abuse, not the clock.
const escapeOfferSeconds = 0;

/// One use before it is accepted.
typedef EscapeDraft = ({
  String reason,
  String onset,
  int severity,
  String description,
});

/// The day of [now] that a use counts for; all lockers use UTC here.
Day utcDay(DateTime now) {
  final utc = now.toUtc();
  return Day(utc.year, utc.month, utc.day);
}

/// The uses of one way out, in the file [path].
class EscapeTracker {
  /// Reads [path]. A missing or broken file has no uses.
  new(this.policy, this.path, this._key) {
    final raw = readJsonObject(path);
    if (raw == null) return;
    if (raw['used_days'] case final List<Object?> days) {
      usedDays.addAll(days.whereType<String>());
    }
    if (raw['justifications'] case final List<Object?> entries) {
      reasons.addAll(entries.whereType<Json>());
    }
    for (final entry in reasons) {
      if (_key?.verify(entry) ?? false) continue;
      // It still counts: else a key nobody can read would lift the limit.
      tampered++;
      guardLog(
        'escape history entry dated ${entry['date'] ?? '?'} failed its HMAC '
        'check: the file was edited, or the key cannot be read. It still '
        'counts.',
      );
    }
  }

  /// The limits.
  final EscapePolicy policy;

  /// The file.
  final String path;

  final HmacKey? _key;

  /// The days with a use, as `YYYY-MM-DD`.
  final List<String> usedDays = [];

  /// Every accepted use, as the file has it, the newest last.
  final List<Json> reasons = [];

  /// How many of the entries read had no good signature.
  int tampered = 0;

  /// The uses in the [days] days up to [today].
  int count(int days, {required Day today}) {
    final before = today.plus(-days);
    var found = 0;
    for (final text in usedDays) {
      final day = _day(text);
      if (day == null) {
        guardLog('escape history has no day "$text"; it does not count');
      } else if (before < day && !(today < day)) {
        found++;
      }
    }
    return found;
  }

  /// Python also reads a day without its zeros.
  static Day? _day(String text) {
    final parts = RegExp(r'^(\d{4})-(\d\d?)-(\d\d?)$').firstMatch(text);
    if (parts == null) return null;
    String two(int part) => parts[part]!.padLeft(2, '0');
    return Day.parse('${parts[1]}-${two(2)}-${two(3)}');
  }

  /// Whether a limit is reached: then the way out is not even shown.
  bool exhausted({required Day today}) =>
      count(7, today: today) >= policy.perWeek ||
      count(30, today: today) >= policy.perMonth ||
      count(90, today: today) >= policy.perQuarter;

  /// The wait before the next use: twice as long for each in 30 days.
  int waitSeconds({required Day today}) =>
      // An edited file can hold any number of uses; 2^40 still fits.
      policy.lockoutSeconds * (1 << min(count(30, today: today), 40));

  /// What is wrong with [draft], for the user; null when it is good.
  static String? complaint(EscapeDraft draft) {
    if (draft.reason.trim().isEmpty) return 'Say what the problem is.';
    if (draft.onset.trim().isEmpty) return 'Say when it started.';
    if (draft.severity < 1 || draft.severity > 10) {
      return 'Severity must be between 1 and 10.';
    }
    final written = draft.description.trim().runes.length;
    return written < EscapePolicy.reasonLength
        ? 'Explain properly: $written/${EscapePolicy.reasonLength} characters.'
        : null;
  }

  /// Signs [draft] and writes it down as a use on [today]; false when the file
  /// cannot be written.
  bool record(EscapeDraft draft, {required Day today}) {
    final entry = <String, Object?>{
      'date': today.key,
      'policy': policy.name,
      'reason': draft.reason.trim(),
      'onset': draft.onset.trim(),
      'severity': draft.severity,
      'description': draft.description.trim(),
    };
    final key = _key;
    reasons.add(key == null ? entry : {...entry, 'hmac': key.sign(entry)});
    if (!usedDays.contains(today.key)) usedDays.add(today.key);
    try {
      writeAtomically(
        path,
        indentedJson({'used_days': usedDays, 'justifications': reasons}),
      );
    } on FileSystemException catch (error) {
      guardLog('could not save escape history $path: $error');
      return false;
    }
    return true;
  }

  /// The last uses, to show his own words again; the newest last.
  List<Json> get recent =>
      reasons.sublist(max(0, reasons.length - EscapePolicy.shownReasons));

  /// Whether the guard's hatch is shown: never without budget, else when
  /// LeetCode was out of reach for long enough or the lock is up long enough.
  bool offered({
    required Day today,
    required double elapsedSeconds,
    required double unverifiableSeconds,
  }) =>
      !exhausted(today: today) &&
      (unverifiableSeconds >= unverifiableHatchSeconds ||
          elapsedSeconds >= escapeOfferSeconds);
}
