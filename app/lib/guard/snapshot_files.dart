/// What the snapshot push keeps on disk (`_snapshot_dedup.py`,
/// `_snapshot_local.py`).
///
/// Both files are for display only: nothing that decides, charges or credits
/// may read them.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Where the hash of the last full push is kept.
String pushStateFile(GuardFiles files) =>
    files.data('snapshot_push_state.json');

/// The copy of the snapshot that the desktop app reads.
String localSnapshotFile(GuardFiles files) => files.data('snapshot.json');

/// SHA-256 of everything in [snapshot] but `generated_at`, so that unchanged
/// content is not pushed again.
String contentHash(Json snapshot) {
  final content = {...snapshot}..remove('generated_at');
  return sha256.convert(ascii.encode(canonicalJson(content))).toString();
}

/// The hash of the last full write to [target], kept in [path]; null forces
/// a write.
String? readPushedHash(String path, {required String target}) {
  final raw = readJsonObject(path);
  if (raw == null) return null;
  final pushed = raw['hash'];
  if (pushed is! String) {
    guardLog('snapshot push state at $path holds no hash');
    return null;
  }
  // A moved node must not stay empty behind a fresh heartbeat.
  if (raw['target'] != target) {
    guardLog('snapshot push state is for another node; pushing in full');
    return null;
  }
  return pushed;
}

/// Records in [path] a successful full write to [target]. Never throws.
bool writePushedHash(String path, String pushed, {required String target}) =>
    _write(path, {
      'hash': pushed,
      'target': target,
    }, 'could not record the pushed snapshot at');

/// Puts [snapshot] in [path]. Never throws.
bool writeLocalSnapshot(String path, Json snapshot) =>
    _write(path, snapshot, 'could not write the local snapshot at');

bool _write(String path, Json content, String failure) {
  try {
    writeAtomically(path, plainJson(content));
  } on FileSystemException catch (error) {
    guardLog('$failure $path: $error');
    return false;
  }
  return true;
}
