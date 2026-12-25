/// The coach's own signed ledger, one credit per reviewed problem
/// (`leetcode_coach/review_ledger.py`).
///
/// It is laid out and signed like the guard's ledger so `earned_time` can
/// check the rows, and is a file of its own because nothing in the coach may
/// reach the guard's. Every credit is written in one rename with the progress
/// row of its day. Without a key, or over a file that does not parse, nothing
/// is written.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/firebase_session.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

const _source = 'leetcode-coach-review';
const _progressSource = 'review';
final _digits = RegExp(r'^[0-9]+$');

/// Nothing was written, for the reason [message].
class LedgerError implements Exception {
  /// A failure for the reason [message].
  const new(this.message);

  /// The reason.
  final String message;

  @override
  String toString() => message;
}

bool _isCredit(Json row, String day) =>
    row['kind'] == 'credit' &&
    row['day'] == day &&
    switch (row['detail']) {
      {'source': _source} => true,
      _ => false,
    };

({int done, int target})? _fact(Json row, String day) {
  if (row
      case {
        'kind': 'progress',
        'detail': {
          'source': _progressSource,
          'for_day': final forDay,
          'done': final String done,
          'target': final String target,
        },
      }
      when forDay == day) {
    if (_digits.hasMatch(done) && _digits.hasMatch(target)) {
      final (one, two) = (int.tryParse(done), int.tryParse(target));
      if (one != null && two != null) return (done: one, target: two);
    }
  }
  return null;
}

/// The row that makes the facts of [day] true, or null when they already are.
Json? _progressRow(
  List<Object?> rows,
  HmacKey key, {
  required String day,
  required int due,
  required String at,
}) {
  final signed = rows.whereType<Json>().where(key.verify).toList();
  final facts = [for (final row in signed) ?_fact(row, day)];
  final paid = signed.where((row) => _isCredit(row, day)).length;
  var target = due > paid ? due : paid;
  if (target < 1) target = 1;
  if (facts.isNotEmpty) target = facts.first.target;
  final done = paid < target ? paid : target;
  if (facts.isNotEmpty && facts.last == (done: done, target: target)) {
    return null;
  }
  return {
    'entry_id': 'progress:$day:$done:$target',
    'kind': 'progress',
    'day': day,
    'created_at': at,
    'amount': 0,
    'device': 'pc',
    'detail': {
      'source': _progressSource,
      'for_day': day,
      'done': '$done',
      'target': '$target',
    },
  };
}

/// The review ledger in one file.
class ReviewLedger {
  /// The ledger at [path], signed with the key in [keyPath].
  const new(this.path, {this.keyPath = defaultKeyPath});

  /// The ledger under [files].
  factory of(GuardFiles files, {String keyPath = defaultKeyPath}) =>
      ReviewLedger(
        '${File(files.coachSessions).parent.path}/review_ledger.json',
        keyPath: keyPath,
      );

  /// The file of the rows.
  final String path;

  /// The file of the signing key.
  final String keyPath;

  HmacKey _key() {
    final List<int> bytes;
    try {
      bytes = File(keyPath).readAsBytesSync();
    } on FileSystemException catch (error) {
      guardLog('cannot read the signing key at $keyPath: $error');
      throw LedgerError('cannot read the signing key at $keyPath: $error');
    }
    if (bytes.every((byte) => byte == 32 || (byte >= 9 && byte <= 13))) {
      guardLog('the signing key at $keyPath is empty');
      throw LedgerError('the signing key at $keyPath is empty');
    }
    return HmacKey(bytes);
  }

  LedgerError _unreadable(Object error) {
    guardLog('review ledger $path is unreadable: $error');
    return LedgerError(
      'the review ledger at $path is unreadable, not overwritten',
    );
  }

  List<Object?> _entries() {
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
      return const [];
    }
    final Object? data;
    try {
      final bytes = File(path).readAsBytesSync();
      // Python finds no JSON behind a byte order mark, which Dart would drop.
      if (bytes case [0xef, 0xbb, 0xbf, ...]) {
        throw const FormatException('byte order mark');
      }
      data = jsonDecode(utf8.decode(bytes));
    } on FileSystemException catch (error) {
      throw _unreadable(error);
    } on FormatException catch (error) {
      throw _unreadable(error.message);
    }
    if (data case {'entries': final List<Object?> entries}) return entries;
    guardLog('review ledger $path has no entries list');
    throw LedgerError(
      'the review ledger at $path has no entries, not overwritten',
    );
  }

  void _write(List<Object?> entries) {
    final text = '${indentedJson({'version': 1, 'entries': entries})}\n';
    try {
      File(path).parent.createSync(recursive: true);
      writeAtomically(path, text);
    } on FileSystemException catch (error) {
      guardLog('review ledger $path not written: $error');
      throw LedgerError('cannot write the review ledger at $path: $error');
    }
  }

  /// Signs and appends the rows for the finished review of [slug] with its
  /// [cause]: the credit, and the progress row "done of target" for the day,
  /// whose target is [due] (the reviews due now, this one included) at the
  /// day's first row and stays. False when [slug] already had its credit. A
  /// [now] in UTC is written as such. Throws [LedgerError], with nothing
  /// changed on disk.
  bool record(String slug, String cause, {required int due, DateTime? now}) {
    final key = _key();
    final entries = _entries();
    final moment = now ?? DateTime.now();
    final at = moment.isUtc ? pythonUtc(moment) : isoLocal(moment);
    final day = at.substring(0, 10);
    final id = 'review:$slug';
    final fresh = !entries.any((e) => e is Json && e['entry_id'] == id);
    final added = <Json>[];
    if (fresh) {
      final credit = <String, Object?>{
        'entry_id': id,
        'kind': 'credit',
        'day': day,
        'created_at': at,
        'amount': 1,
        'device': 'pc',
        'detail': {
          'title_slug': slug,
          'cause': cause,
          'source': _source,
          'finished_at': '${moment.millisecondsSinceEpoch ~/ 1000}',
        },
      };
      added.add({...credit, 'hmac': key.sign(credit)});
    }
    final tally = _progressRow(
      [...entries, ...added],
      key,
      day: day,
      due: due,
      at: at,
    );
    if (tally != null) added.add({...tally, 'hmac': key.sign(tally)});
    if (added.isNotEmpty) _write([...entries, ...added]);
    return fresh;
  }
}
