/// Brings the poll forward when the tutor rewrites `review_due.json`
/// (`_review_file_watch.py`), so the lock does not wait 30 s to see that the
/// last card is rated. It reads and verifies nothing: the poll does.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// The gap between two looks at the file.
const watchStep = Duration(seconds: 1);

/// What tells one version of a file from the next: inode, size and the time of
/// the last change in seconds and nanoseconds.
typedef FileSignature = (int inode, int size, int seconds, int nanos);

const _currentFolder = -100;
const _basicStats = 0x7ff;
const _noSuchFile = 2;

// `dart:io` tells neither the inode nor the nanoseconds. `statx` has the same
// layout on every processor.
@Native<Int32 Function(Int32, Pointer<Uint8>, Int32, Uint32, Pointer<Uint8>)>(
  symbol: 'statx',
  isLeaf: true,
)
external int _statx(
  int folder,
  Pointer<Uint8> path,
  int flags,
  int mask,
  Pointer<Uint8> answer,
);

@Native<Pointer<Int32> Function()>(symbol: '__errno_location', isLeaf: true)
external Pointer<Int32> _errno();

/// The signature of [path], or null when there is no such file.
///
/// Throws a [FileSystemException] when it cannot be asked.
FileSignature? fileSignature(String path) {
  final name = Uint8List.fromList([...utf8.encode(path), 0]);
  final answer = Uint8List(256);
  final result = _statx(
    _currentFolder,
    name.address,
    0,
    _basicStats,
    answer.address,
  );
  if (result != 0) {
    final code = _errno().value;
    if (code == _noSuchFile) return null;
    throw FileSystemException('cannot stat', path, OSError('statx', code));
  }
  final fields = ByteData.sublistView(answer);
  int long(int at) => fields.getInt64(at, Endian.host);
  return (long(32), long(40), long(112), fields.getUint32(120, Endian.host));
}

/// One [step] per turn of the window's watch loop; true brings the poll
/// forward.
class DueFileWatch {
  /// Watches the tutor's file of [files] only while [active] says so.
  ///
  /// [clock] is a time that never goes back.
  new(
    this.files,
    this.active, {
    Duration Function()? clock,
    this.signature = fileSignature,
  }) : _clock = clock ?? _sinceStart();

  /// Where the tutor's folder is.
  final GuardFiles files;

  /// Whether the answer can matter now.
  final bool Function() active;

  /// Asks for the file's version.
  final FileSignature? Function(String path) signature;

  final Duration Function() _clock;
  Duration _next = Duration.zero;
  FileSignature? _seen;
  bool _primed = false;
  bool _warned = false;
  bool _statWarned = false;

  static Duration Function() _sinceStart() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// Whether the file changed since the last look. Never throws.
  bool step() {
    try {
      return _step();
    } on Object catch (error, trace) {
      if (!_warned) {
        _warned = true;
        guardLog(
          'the review file watch failed; will keep watching: $error\n$trace',
        );
      }
      return false;
    }
  }

  bool _step() {
    if (!active()) {
      // The poll that turns it on again reads the file fresh.
      _primed = false;
      return false;
    }
    final now = _clock();
    if (now < _next) return false;
    _next = now + watchStep;
    final seen = _look();
    final changed = _primed && seen != _seen;
    _seen = seen;
    _primed = true;
    return changed;
  }

  FileSignature? _look() {
    try {
      return signature('${files.tutor}/review_due.json');
    } on FileSystemException catch (error) {
      if (!_statWarned) {
        _statWarned = true;
        guardLog('review_due.json cannot be stat-ed: $error');
      }
      return null;
    }
  }
}
