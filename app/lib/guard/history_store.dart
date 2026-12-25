/// `history/<slug>.json`: the copied submissions of one problem
/// (`_history_store.py`, which documents the shape and the reader's contract).
///
/// For display only: nothing that mints, charges or unlocks may import this
/// library. Python writes the same files.
library;

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/history_queries.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// A submission whose code failed this many reads is not asked for again.
const codeTries = 3;

/// The same cap for the failure detail, counted apart (`failure_tries`).
const failureTries = 3;

const _accepted = 'Accepted';
final _slug = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');

/// Whether [slug] can name a file (`attempts.json` is editable: no `../x`).
bool validHistorySlug(String slug) => _slug.hasMatch(slug);

/// Where the mirror of [slug] lives.
String historyPath(GuardFiles files, String slug) =>
    files.data('history/$slug.json');

/// One problem's copied submissions, keyed by submission id.
class Mirror {
  /// An empty mirror of [slug].
  new(
    this.slug, {
    this.fetchedAt = 0,
    this.complete = false,
    this.nextOffset = 0,
    Map<String, Json>? rows,
  }) : rows = rows ?? {};

  /// The problem.
  final String slug;

  /// When it was last brought up to date, in Unix seconds.
  int fetchedAt;

  /// Whether the oldest page has been merged.
  bool complete;

  /// The offset of the page still owed.
  int nextOffset;

  /// The rows as the file has them, keys this library does not know included.
  final Map<String, Json> rows;

  /// The newest submission's Unix seconds; 0 when there is none.
  int newest() => rows.isEmpty
      ? 0
      : rows.values.map(_stamp).reduce((a, b) => a > b ? a : b);

  /// Ids still lacking code or (failed rows) failure detail, newest first.
  List<String> owed() => [
    for (final row in _newestFirst(rows.values))
      if (_owesCode(row) || _owesFailure(row)) '${row['id']}',
  ];

  /// Stores what one read gave, or counts a failed read of what was owed.
  void setDetail(String submissionId, Detail? detail) {
    final row = rows[submissionId]!;
    final owesCode = _owesCode(row);
    final owesFailure = _owesFailure(row);
    if (detail?.code case final code?) {
      row['code'] = code;
      row.remove('code_tries');
    } else if (owesCode) {
      row['code_tries'] = _count(row, 'code_tries') + 1;
    }
    if (!owesFailure) return;
    if (detail == null) {
      row['failure_tries'] = _count(row, 'failure_tries') + 1;
    } else {
      final status = '${row['status'] ?? 'None'}';
      row['failure'] = buildFailure(status, detail.failure);
      row.remove('failure_tries');
    }
  }

  /// Failed rows holding `failure`, and failed rows.
  (int, int) withFailure() {
    final failed = rows.values.where(_failed);
    return (
      failed.where((row) => row.containsKey('failure')).length,
      failed.length,
    );
  }

  /// How many rows hold their code.
  int withCode() => rows.values.where((row) => row.containsKey('code')).length;

  /// Adds or refreshes rows; a stored `code` survives the refresh.
  void merge(List<HistoryRow> got) {
    for (final one in got) {
      rows.putIfAbsent(one.submissionId, () => {'id': one.submissionId})
        ..['status'] = one.status
        ..['lang'] = one.lang
        ..['timestamp'] = one.at
        ..['runtime'] = one.runtime
        ..['memory'] = one.memory;
    }
  }
}

int _number(Object? value) => value is int ? value : 0;

int _count(Json row, String key) => _number(row[key]);

int _stamp(Json row) => _number(row['timestamp']);

bool _failed(Json row) => row['status'] != _accepted;

bool _owesCode(Json row) =>
    !row.containsKey('code') && _count(row, 'code_tries') < codeTries;

bool _owesFailure(Json row) =>
    _failed(row) &&
    !row.containsKey('failure') &&
    _count(row, 'failure_tries') < failureTries;

/// Newest first; equal times keep their order, as in Python.
List<Json> _newestFirst(Iterable<Json> rows) {
  final list = [...rows.indexed]
    ..sort((a, b) {
      final newer = _stamp(b.$2).compareTo(_stamp(a.$2));
      return newer != 0 ? newer : a.$1.compareTo(b.$1);
    });
  return [for (final (_, row) in list) row];
}

/// The mirror of [slug]; an empty one when absent or unreadable.
Mirror loadMirror(GuardFiles files, String slug) {
  final raw = readJsonObject(historyPath(files, slug));
  if (raw == null) return Mirror(slug);
  final submissions = raw['submissions'];
  if (submissions is! List<Object?>) {
    guardLog('history for $slug is unreadable; starting it again');
    return Mirror(slug);
  }
  final offset = _number(raw['next_offset']);
  return Mirror(
    slug,
    fetchedAt: _number(raw['fetched_at']),
    complete: raw['complete'] == true,
    nextOffset: offset > 0 ? offset : 0,
    rows: {
      for (final row in submissions)
        if (row case final Json item)
          if (item['id'] case final String id) id: item,
    },
  );
}

/// Writes [mirror] in one step, newest submission first. Throws a
/// `FileSystemException` when it cannot.
void saveMirror(GuardFiles files, Mirror mirror) {
  writeAtomically(
    historyPath(files, mirror.slug),
    indentedJson({
      'slug': mirror.slug,
      'fetched_at': mirror.fetchedAt,
      'complete': mirror.complete,
      'next_offset': mirror.nextOffset,
      'submissions': _newestFirst(mirror.rows.values),
    }, indent: ' '),
  );
}
