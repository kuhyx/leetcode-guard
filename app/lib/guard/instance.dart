/// One gate process at a time (`_instance.py`).
///
/// The afternoon retry fires while the morning run may still wait behind the
/// workout lock; two of them would make him clear the gate twice.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';

/// Takes the lock on [path] for as long as this process lives, and leaves its
/// process id there for the reader. Null, with a line in the log, when another
/// run has it (Python's too) or when it cannot be taken.
FileLock? takeInstance(String path) {
  FileLock? lock;
  try {
    lock = FileLock.tryTake(path);
    if (lock == null) {
      guardLog('another leetcode-guard run already holds $path: standing down');
      return null;
    }
    File(path).writeAsStringSync('$pid');
    return lock;
  } on FileSystemException catch (error) {
    lock?.release();
    guardLog('cannot take the instance lock $path: $error');
    return null;
  }
}
