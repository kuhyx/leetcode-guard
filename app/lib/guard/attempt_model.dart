/// The shape of `attempts.json`: one record per local day and problem
/// (`_attempt_model.py`).
///
/// Anyone can edit the file, so it is for display only: nothing that decides
/// may import this library.
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

const _version = 1;

/// Records older than this many days are dropped.
const retentionDays = 180;

/// The tabs the browser extension reports.
const attemptTabs = ['description', 'editorial', 'solutions', 'submissions'];

/// The theory states a record may hold, as in the curriculum.
const theoryValues = ['none', 'done', 'pending', 'unknown'];

// Far past year 9999, and before `seconds * 1000` can wrap round.
const _farthestSecond = 1000000000000;

/// One visible-tab heartbeat, stamped by the server's clock.
class Beat {
  /// [tab] was visible at [at], in unix seconds.
  const new(this.at, this.tab);

  /// Unix seconds.
  final int at;

  /// The visible tab.
  final String tab;
}

/// A LeetCode submission as a record keeps it.
class AttemptSubmission {
  /// LeetCode's [status] for a submission made [at] unix seconds.
  const new(this.status, this.at);

  /// LeetCode's `statusDisplay`, such as `Wrong Answer`.
  final String status;

  /// Unix seconds.
  final int at;
}

/// A submission of any status, as LeetCode lists it.
typedef SubmissionRow = ({String id, String slug, String status, int at});

/// Everything measured for one problem on one local day.
class AttemptRecord {
  /// The record of [slug] on [day] (`YYYY-MM-DD`).
  new(
    this.day,
    this.slug, {
    List<Beat>? beats,
    Map<String, AttemptSubmission>? submissions,
    this.theoryAtSolve,
  }) : beats = beats ?? [],
       submissions = submissions ?? {};

  /// The local day, `YYYY-MM-DD`.
  final String day;

  /// The problem's `titleSlug`.
  final String slug;

  /// The heartbeats, oldest first.
  final List<Beat> beats;

  /// The submissions by their id.
  final Map<String, AttemptSubmission> submissions;

  /// The theory state when solved: set once, never overwritten.
  String? theoryAtSolve;
}

/// The local day of the unix time [seconds].
///
/// Throws an [ArgumentError] outside the years 1 to 9999, as Python does.
String dayOf(int seconds) {
  if (seconds.abs() < _farthestSecond) {
    final here = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    if (here.year >= 1 && here.year <= 9999) return Day.local(here).key;
  }
  throw ArgumentError.value(seconds, 'seconds', 'no calendar day');
}

/// The key of a record inside the file.
String recordKey(String day, String slug) => '$day|$slug';

/// The oldest day a record may have on [today] and still be kept.
String attemptCutoff(Day today) => today.plus(-retentionDays).key;

/// Drops the records older than [retentionDays] before [today].
void pruneAttempts(Map<String, AttemptRecord> records, Day today) {
  final floor = attemptCutoff(today);
  records.removeWhere((_, found) => found.day.compareTo(floor) < 0);
}

List<Beat>? _beats(Object? value) {
  if (value is! List) return null;
  final beats = <Beat>[];
  for (final item in value) {
    if (item case [final int at, final String tab]) {
      beats.add(Beat(at, tab));
    } else {
      return null;
    }
  }
  return beats;
}

Map<String, AttemptSubmission>? _submissions(Object? value) {
  if (value is! Json) return null;
  final found = <String, AttemptSubmission>{};
  for (final MapEntry(:key, value: row) in value.entries) {
    if (row case {'status': final String status, 'at': final int at}) {
      found[key] = AttemptSubmission(status, at);
    } else {
      return null;
    }
  }
  return found;
}

/// One record, or null when any field is off.
AttemptRecord? _record(String key, Object? value) {
  if (value is! Json) return null;
  final beats = _beats(value['beats']);
  final submissions = _submissions(value['submissions']);
  final theory = value['theory_at_solve'];
  if (beats == null || submissions == null) return null;
  if (theory is! String? ||
      (theory != null && !theoryValues.contains(theory))) {
    return null;
  }
  if (value case {'day': final String day, 'slug': final String slug}) {
    // Python has no year 0.
    if (Day.parse(day) == null || day.startsWith('0000')) return null;
    if (key != recordKey(day, slug)) return null;
    return AttemptRecord(
      day,
      slug,
      beats: beats,
      submissions: submissions,
      theoryAtSolve: theory,
    );
  }
  return null;
}

/// The records of a decoded file, or null for a wrong version or container.
///
/// One bad record is dropped with a line in the log, so that it cannot hide
/// the rest.
Map<String, AttemptRecord>? parseAttempts(Object? raw) {
  if (raw is! Json || raw['version'] != _version) {
    guardLog('attempts.json has an unexpected shape or version');
    return null;
  }
  final rows = raw['records'];
  if (rows is! Json) {
    guardLog('attempts.json has no records object');
    return null;
  }
  final records = <String, AttemptRecord>{};
  for (final MapEntry(:key, :value) in rows.entries) {
    if (_record(key, value) case final found?) {
      records[key] = found;
    } else {
      guardLog('attempts.json record $key is malformed; dropped');
    }
  }
  return records;
}

/// The JSON document for [records].
Json attemptsDocument(Map<String, AttemptRecord> records) => {
  'version': _version,
  'records': <String, Object?>{
    for (final MapEntry(:key, value: found) in records.entries)
      key: <String, Object?>{
        'day': found.day,
        'slug': found.slug,
        'beats': [
          for (final beat in found.beats) <Object?>[beat.at, beat.tab],
        ],
        'submissions': <String, Object?>{
          for (final MapEntry(key: id, value: sub) in found.submissions.entries)
            id: <String, Object?>{'status': sub.status, 'at': sub.at},
        },
        'theory_at_solve': ?found.theoryAtSolve,
      },
  },
};
