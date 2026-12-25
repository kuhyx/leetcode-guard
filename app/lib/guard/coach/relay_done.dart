/// The done-map: every finished rid and its result
/// (`leetcode_coach/relay/done.py`, DOCS-coach-relay.md 1).
///
/// A client that lost the answer sends the SAME rid again, and the relay must
/// re-answer it, never re-run it. So every result lands here before anyone is
/// told. Kept in `requests_done.jsonl` for 30 days, so a restart still knows;
/// a desktop result is forgotten after 24 h.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/relay_protocol.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;
import 'package:leetcode_guard/guard/safe_file.dart';

/// One day.
const int dayMs = 24 * 3600 * 1000;

/// How long a result is kept.
const int keepMs = 30 * dayMs;

/// How long a desktop result is answered.
const int desktopKeepMs = dayMs;

/// One finished request.
class Done {
  /// A finished request.
  const new(this.rid, this.at, this.transport, this.result);

  /// Its ULID.
  final String rid;

  /// When it finished, unix ms.
  final int at;

  /// Who asked.
  final String transport;

  /// What was answered.
  final Map<String, Object?> result;
}

Done? _parse(String line) {
  try {
    if (decodeLine(line) case {
      'rid': final Object rid,
      'at': final Object at,
      'transport': final Object transport,
      'result': final Map<String, Object?> result,
    }) {
      return Done(
        '$rid',
        switch (at) {
          final num n when n.isFinite => n.toInt(),
          _ => int.parse('$at'),
        },
        '$transport',
        result,
      );
    }
    guardLog('done-map line skipped: a field is missing or wrong');
  } on FormatException catch (error) {
    guardLog('done-map line skipped: $error');
  }
  return null;
}

/// Finished rids, in memory and on disk.
class DoneMap {
  /// Loads [path], dropping (and compacting away) expired results.
  new(this.path, this._clock) {
    final lines = File(path).existsSync() ? readLines(path) : <String>[];
    // `splitlines` has no empty part after the last line end.
    if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
    final cutoff = _clock() - keepMs;
    for (final line in lines) {
      final done = isBlank(line) ? null : _parse(line);
      if (done != null && done.at >= cutoff) _done[done.rid] = done;
    }
    if (_done.length != lines.length) _rewrite();
  }

  /// The file.
  final String path;

  final int Function() _clock;
  final Map<String, Done> _done = {};

  List<int> _line(Done done) {
    final record = {
      'rid': done.rid,
      'at': done.at,
      'transport': done.transport,
      'result': done.result,
    };
    return utf8.encode('${unicodeJson(record)}\n');
  }

  /// `Path.with_suffix(".tmp")`.
  String get _temp {
    final dot = path.lastIndexOf('.');
    final named = dot > path.lastIndexOf('/') + 1;
    return '${named ? path.substring(0, dot) : path}.tmp';
  }

  void _rewrite() {
    File(path).parent.createSync(recursive: true);
    File(_temp)
      ..writeAsBytesSync([for (final d in _done.values) ..._line(d)])
      ..renameSync(path);
  }

  /// Records [rid]'s result (before any client is told about it).
  void put(String rid, String transport, Map<String, Object?> result) {
    final done = Done(rid, _clock(), transport, result);
    _done[rid] = done;
    final file = File(path);
    // Makes the file readable by its owner only; `dart:io` cannot.
    if (!file.existsSync()) FileLock.tryTake(path)?.release();
    file.writeAsBytesSync(_line(done), mode: FileMode.append);
  }

  /// The finished request, unless it expired (24 h for the desktop).
  Done? get(String rid) {
    final done = _done[rid];
    if (done == null) return null;
    final keep = done.transport == 'desktop' ? desktopKeepMs : keepMs;
    return _clock() - done.at <= keep ? done : null;
  }
}
