/// The PC's kept ticks, in `<DATA_DIR>/solve_steps.json`.
///
/// Display-only, like `attempts.json`: anyone can edit it, so nothing that
/// decides, charges or credits may import it (`display_only_test.dart`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/solve_steps.dart';

/// Ticks kept in the file at [path], read once.
class FileStepTicks extends MemoryStepTicks {
  /// Reads [path]; without it, or with a broken one, there are no ticks.
  new(this.path) : super(readJsonObject(path));

  /// The file.
  final String path;

  @override
  void keep(String slug, int done) {
    super.keep(slug, done);
    try {
      File(path).parent.createSync(recursive: true);
      writeAtomically(path, jsonEncode(counts));
    } on FileSystemException catch (error) {
      // A tick that is not kept must never cost the lock its window.
      guardLog('cannot keep the steps in $path: $error');
    }
  }
}
