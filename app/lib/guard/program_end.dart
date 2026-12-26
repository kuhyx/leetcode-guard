/// How a command line program ends when the reader of its output has gone,
/// as in `leetcode-guard --status | head -1`.
///
/// Dart has no SIGPIPE: the write fails as an error of the output itself.
/// That is no fault of the guard, so the text is dropped, and the work and
/// the exit code stay as they are. After such a failure a `flush` of that
/// output never ends; the program then hung, or ended with 0 instead of its
/// own code (ee0f2db9).
library;

import 'dart:async';
import 'dart:io';

const _brokenPipe = 32;

/// Whether [error] says that nobody reads this process's output any more.
/// The output has no name; a file that fails has one, and a connection fails
/// as a `SocketException`.
bool readerGone(Object error) =>
    error is FileSystemException &&
    (error.path ?? '').isEmpty &&
    error.osError?.errorCode == _brokenPipe;

/// Ends once [output] has written all it holds, or can write no more.
/// [failed] hears of every failure but a reader that has gone.
Future<void> drained(
  IOSink output, {
  required void Function(Object error, StackTrace stack) failed,
}) async {
  try {
    await Future.any([output.done, output.flush()]);
  } on Object catch (error, stack) {
    if (!readerGone(error)) failed(error, stack);
  }
}

/// Ends the process with [code] once what it printed is written.
Future<void> endProgram(
  int code, {
  required void Function(Object error, StackTrace stack) failed,
  void Function(int code) end = exit,
}) async {
  // Not both at once: [failed] may print on stderr, which a flush locks.
  await drained(stdout, failed: failed);
  await drained(stderr, failed: failed);
  end(code);
}
