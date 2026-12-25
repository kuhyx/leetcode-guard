/// `attempts.json`: heartbeats, submissions and theory snapshots per day
/// (`_attempt_store.py`, `_attempt_io.py`, `_attempt_paths.py`).
///
/// Every write reads, changes and writes under the lock Python takes too, so
/// neither loses the other's update. No I/O trouble reaches the caller. For
/// display only: nothing that decides may import this library.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/attempt_model.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// A same-tab beat closer than this to the one before is not recorded.
const dedupeSeconds = 10;

/// What a write did.
enum WriteOutcome {
  /// The file has the change.
  written,

  /// There was nothing to change.
  skipped,

  /// The lock or the write failed; the log says why.
  failed,
}

typedef _Records = Map<String, AttemptRecord>;

/// Changes the records and says how many things changed.
typedef _Mutation = int Function(_Records records, Day today);

/// The attempts file.
class AttemptStore {
  /// The store in the file [path].
  const new(this.path, {this.timing = const LockTiming()});

  /// The store among [files].
  factory of(GuardFiles files, {LockTiming timing = const LockTiming()}) =>
      AttemptStore(files.data('attempts.json'), timing: timing);

  /// The file.
  final String path;

  /// How long a write waits for the lock.
  final LockTiming timing;

  /// Every record. A missing or bad file is empty; a read changes nothing.
  Map<String, AttemptRecord> load() => _read() ?? {};

  /// The records; empty without a file, null when the file is no good.
  _Records? _read() {
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
      return {};
    }
    try {
      final bytes = File(path).readAsBytesSync();
      // The decoder would drop a byte order mark; Python refuses the file.
      if (bytes case [0xEF, 0xBB, 0xBF, ...]) {
        throw const FormatException('unexpected byte order mark');
      }
      return parseAttempts(jsonDecode(utf8.decode(bytes)));
    } on Exception catch (error) {
      guardLog('attempts.json $path is unreadable: $error');
      return null;
    }
  }

  /// Moves a bad file to `.corrupt`, over an older one.
  void _setAside() {
    final aside = '$path.corrupt';
    guardLog('attempts.json $path is corrupt; moving it to $aside');
    try {
      final isFolder = FileSystemEntity.isDirectorySync(path);
      (isFolder ? Directory(path) : File(path)).renameSync(aside);
    } on FileSystemException catch (error) {
      guardLog('could not set $path aside; it will be overwritten: $error');
    }
  }

  Future<(WriteOutcome, int)> _update(DateTime now, _Mutation mutate) async {
    final today = Day.parse(dayOf(now.millisecondsSinceEpoch ~/ 1000))!;
    final done = await withFileLock('$path.lock', () async {
      var records = _read();
      if (records == null) {
        _setAside();
        records = {};
      }
      final changed = mutate(records, today);
      if (changed == 0) return (WriteOutcome.skipped, 0);
      pruneAttempts(records, today);
      try {
        writeAtomically(path, plainJson(attemptsDocument(records)));
      } on FileSystemException catch (error) {
        guardLog('could not write $path: $error');
        return (WriteOutcome.failed, 0);
      }
      return (WriteOutcome.written, changed);
    }, timing: timing);
    return done ?? (WriteOutcome.failed, 0);
  }

  /// Adds a heartbeat of [tab] to today's record of [slug].
  ///
  /// [now] is the server's clock. One that moved back counts as the beat
  /// before, so the list stays in order.
  Future<WriteOutcome> addBeat(
    String slug,
    String tab, {
    required DateTime now,
  }) async {
    final (outcome, _) = await _update(now, (records, _) {
      var stamp = now.millisecondsSinceEpoch ~/ 1000;
      final day = dayOf(stamp);
      final found = records.putIfAbsent(
        recordKey(day, slug),
        () => AttemptRecord(day, slug),
      );
      if (found.beats.lastOrNull case final last?) {
        if (stamp < last.at) stamp = last.at;
        if (last.tab == tab && stamp - last.at < dedupeSeconds) return 0;
      }
      found.beats.add(Beat(stamp, tab));
      return 1;
    });
    return outcome;
  }

  /// Puts each of [rows] in the record of the day it was made, and says how
  /// many were new; none when the write failed.
  ///
  /// A known id keeps its first status. A row too old to be kept is ignored.
  Future<int> mergeSubmissions(
    Iterable<SubmissionRow> rows, {
    required DateTime now,
  }) async {
    final batch = rows.toList();
    if (batch.isEmpty) return 0;
    final (_, added) = await _update(now, (records, today) {
      final floor = attemptCutoff(today);
      var added = 0;
      for (final (:id, :slug, :status, :at) in batch) {
        final day = dayOf(at);
        if (day.compareTo(floor) < 0) continue;
        final found = records.putIfAbsent(
          recordKey(day, slug),
          () => AttemptRecord(day, slug),
        );
        if (!found.submissions.containsKey(id)) {
          found.submissions[id] = AttemptSubmission(status, at);
          added++;
        }
      }
      return added;
    });
    return added;
  }

  /// Sets the theory state of the record of [slug] on [day], once.
  ///
  /// True only when the record exists and had none yet. Throws an
  /// [ArgumentError] when [theory] is not one of [theoryValues].
  Future<bool> snapshotTheory(
    String day,
    String slug,
    String theory, {
    required DateTime now,
  }) async {
    if (!theoryValues.contains(theory)) {
      throw ArgumentError.value(theory, 'theory', 'one of $theoryValues');
    }
    final (outcome, _) = await _update(now, (records, _) {
      final found = records[recordKey(day, slug)];
      if (found == null || found.theoryAtSolve != null) return 0;
      found.theoryAtSolve = theory;
      return 1;
    });
    return outcome == WriteOutcome.written;
  }
}
