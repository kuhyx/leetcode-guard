/// Files that other processes read and write too.
///
/// `dart:io` cannot make a file only its owner can read, and its own file
/// locks do not stop Python's `flock`. So this asks the C library.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/ledger.dart';

const _readWrite = 0x2;
const _create = 0x40;
// Without it a browser this process starts would keep the lock for ever.
const _closeOnExec = 0x80000;
const _onlyNew = 0x80;
const _onlyOwner = 0x180; // 0600
const int _exclusiveNow = 0x2 | 0x4;
const _unlock = 0x8;

@Native<Int32 Function(Pointer<Uint8>, Int32, VarArgs<(Uint32,)>)>(
  symbol: 'open',
  isLeaf: true,
)
external int _open(Pointer<Uint8> path, int flags, int mode);

@Native<Int32 Function(Int32, Int32)>(symbol: 'flock', isLeaf: true)
external int _flock(int descriptor, int operation);

@Native<Int32 Function(Int32)>(symbol: 'close', isLeaf: true)
external int _close(int descriptor);

/// Opens [path]; with [create], makes it and its folder when they are missing.
int _openOwn(
  String path, {
  int flags = 0,
  bool create = true,
  int mode = _onlyOwner,
}) {
  if (create) File(path).parent.createSync(recursive: true);
  final name = Uint8List.fromList([...utf8.encode(path), 0]);
  final descriptor = _open(
    name.address,
    _readWrite | (create ? _create : 0) | _closeOnExec | flags,
    mode,
  );
  if (descriptor < 0) throw FileSystemException('cannot open', path);
  return descriptor;
}

/// Puts [text] in [path] in one step: a reader sees the old file or the new
/// one, even if this process dies half way.
///
/// Only the owner can read it, before the first letter is in it. Throws a
/// [FileSystemException] when it cannot; [path] is then as it was.
///
/// The lock calls this on the thread that draws. So on Linux, a write over an
/// old file does not wait for the disk: that wait took seconds on a busy PC
/// (`lock.frame`, 2026-12-30), and the kernel does not count it as a stall of
/// the PC. ext4 still writes the new data before it commits the rename
/// (`auto_da_alloc`), so a crash leaves the old file or the new one. A power
/// cut may lose the last few seconds. A new file and the phone still wait.
void writeAtomically(String path, String text) {
  final temp = File('$path.$pid.tmp');
  // One left by a process that died may be open to others.
  if (temp.existsSync()) temp.deleteSync();
  _close(_openOwn(temp.path, flags: _onlyNew));
  temp
    ..writeAsStringSync(
      text,
      flush: !(Platform.isLinux && File(path).existsSync()),
    )
    ..renameSync(path);
}

/// A lock that keeps out every other process, Python's too, and every other
/// [FileLock] of this one. The kernel drops it when the process dies.
class FileLock {
  new _(this._descriptor);

  /// Takes the lock on [path] now, or gives null when somebody has it.
  ///
  /// Throws a [FileSystemException] when [path] cannot be opened, which
  /// without [create] includes a missing file. A new file gets [mode].
  static FileLock? tryTake(
    String path, {
    bool create = true,
    int mode = _onlyOwner,
  }) {
    final descriptor = _openOwn(path, create: create, mode: mode);
    if (_flock(descriptor, _exclusiveNow) == 0) return FileLock._(descriptor);
    _close(descriptor);
    return null;
  }

  int? _descriptor;

  /// A path to the very file that is locked, also after its name has gone to
  /// another file. Only while the lock is held.
  String get heldFile => '/proc/self/fd/$_descriptor';

  /// Gives the lock back. The file stays.
  void release() {
    if (_descriptor case final descriptor?) {
      // A program being started right now has a copy of the descriptor for a
      // moment, and closing ours alone would leave the lock with it.
      _flock(descriptor, _unlock);
      _close(descriptor);
    }
    _descriptor = null;
  }
}

/// How long to wait for a [FileLock], and how.
class LockTiming {
  /// Two seconds, asking every 50 ms, like Python.
  const new({
    this.timeout = const Duration(seconds: 2),
    this.interval = const Duration(milliseconds: 50),
    this.sleep = Future<void>.delayed,
  });

  /// After this long the caller goes without.
  final Duration timeout;

  /// The pause between two tries.
  final Duration interval;

  /// Waits; tests pass one that does not.
  final Future<void> Function(Duration) sleep;
}

/// Runs [body] while it holds the lock on [path].
///
/// Gives null, and says why in the log, when the lock cannot be had: the
/// caller then skips its write. What [body] throws comes through.
Future<T?> withFileLock<T extends Object>(
  String path,
  Future<T> Function() body, {
  LockTiming timing = const LockTiming(),
}) async {
  FileLock? lock;
  var waited = Duration.zero;
  try {
    while ((lock = FileLock.tryTake(path)) == null) {
      if (waited >= timing.timeout) {
        guardLog('lock $path not obtained in time; skipping the write');
        return null;
      }
      await timing.sleep(timing.interval);
      waited += timing.interval;
    }
  } on FileSystemException catch (error) {
    guardLog('cannot open the lock $path; skipping the write: $error');
    return null;
  }
  try {
    return await body();
  } finally {
    lock?.release();
  }
}
