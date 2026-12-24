/// Reading and writing the ledger file (`_ledger_io.py`).
///
/// A row whose signature fails is kept in the file and reported, never
/// dropped; whether it counts is `balance.dart`'s decision.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Where the guard's warnings go; the service's journal keeps stderr.
void Function(String line) guardLog = stderr.writeln;

/// Every entry, and what is known about their signatures.
class Ledger {
  /// An empty ledger.
  new({required this.keyReadable});

  /// The ledger in [path], every entry checked with [key].
  ///
  /// Never throws. A file that cannot be read is an empty ledger: a balance
  /// of zero, which locks rather than unlocks, and says so in the log.
  factory load(String path, HmacKey? key) {
    final ledger = Ledger(keyReadable: key != null);
    if (key == null) {
      guardLog('HMAC key unreadable: ledger integrity checking is OFF');
    }
    final file = File(path);
    if (!file.existsSync()) return ledger;
    final Object? raw;
    try {
      raw = jsonDecode(file.readAsStringSync());
    } on Exception catch (error) {
      guardLog('ledger at $path is unreadable, taken as empty: $error');
      return ledger;
    }
    if (raw case {'entries': final List<Object?> rows}) {
      for (final row in rows) {
        ledger._take(row, key);
      }
    } else {
      guardLog('ledger at $path has no entries array, taken as empty');
    }
    if (ledger.tampered > 0) {
      guardLog(
        '${ledger.tampered} ledger entries failed their signature check: kept '
        'on disk, and forged credits are not counted',
      );
    }
    return ledger;
  }

  /// The entries by id, in the file's order.
  final Map<String, LedgerEntry> entries = {};

  /// False when no signature could be checked at all, so none says anything.
  final bool keyReadable;

  /// Entries whose signature failed against a readable key: someone's edit.
  int tampered = 0;

  /// Rows that are no entries.
  int unparsable = 0;

  void _take(Object? row, HmacKey? key) {
    final entry = LedgerEntry.fromJson(row);
    if (entry == null) {
      unparsable++;
      guardLog('the ledger holds an unreadable entry: $row');
      return;
    }
    final checked = key == null ? entry : entry.check(key);
    if (key != null && !checked.verified) tampered++;
    entries[entry.id] = checked;
  }

  /// Whether [entry] may count in his favour: its signature fits, or, with no
  /// key to check any, this device wrote it. Without that second rule one
  /// `chmod` on the key would lock the PC for good.
  bool trusts(LedgerEntry entry) =>
      keyReadable ? entry.verified : entry.device == deviceId;

  /// Whether an entry with this [id] is there.
  bool has(String id) => entries.containsKey(id);

  /// Every entry of one [kind].
  Iterable<LedgerEntry> ofKind(String kind) =>
      entries.values.where((entry) => entry.kind == kind);

  /// The problems recorded here as solved: at least these, never "all". Works
  /// without LeetCode's cookies, which die about every two weeks.
  Set<String> get solvedSlugs => {
    for (final entry in entries.values)
      if (entry.kind == Kind.credit || entry.kind == Kind.seen)
        if (entry.detail['title_slug'] case final slug? when slug.isNotEmpty)
          slug,
  };

  /// Those of [solvedSlugs] that may count in his favour.
  Set<String> get trustedSolvedSlugs => {
    for (final entry in entries.values)
      if ((entry.kind == Kind.credit || entry.kind == Kind.seen) &&
          trusts(entry))
        if (entry.detail['title_slug'] case final slug? when slug.isNotEmpty)
          slug,
  };

  /// Adds what is not there yet and says how many that was. An entry that is
  /// there stays as it is: a later run must not move a credit's day.
  int append(Iterable<LedgerEntry> added) {
    final before = entries.length;
    for (final entry in added) {
      entries.putIfAbsent(entry.id, () => entry);
    }
    return entries.length - before;
  }

  /// Writes the ledger to [path]; false (and logged) when that failed.
  bool save(String path) {
    final rows = [for (final entry in entries.values) entry.toJson()];
    try {
      writeAtomically(path, indentedJson({'version': 1, 'entries': rows}));
    } on FileSystemException catch (error) {
      guardLog('could not write the ledger to $path: $error');
      return false;
    }
    return true;
  }
}

/// Puts [text] in [path] in one step: a reader sees the old file or the new
/// one, even if this process dies half way (`_atomic_json.py`).
void writeAtomically(String path, String text) {
  final temp = File('$path.$pid.tmp');
  temp.parent.createSync(recursive: true);
  temp
    ..writeAsStringSync(text, flush: true)
    ..renameSync(path);
}
