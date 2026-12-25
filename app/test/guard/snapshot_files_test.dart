import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/snapshot_files.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('hashes and reads as Python does', () {
    final log = catchLog();
    final files = tempHome();
    final state = pushStateFile(files);
    final local = localSnapshotFile(files);
    for (final row in golden('snapshot_files')) {
      switch (row) {
        case {'snapshot': final Json snapshot, 'hash': final String hash}:
          expect(contentHash(snapshot), hash);
          expect(writeLocalSnapshot(local, snapshot), isTrue);
          expect(File(local).readAsStringSync(), row['local']);
        case {'state': final String? text, 'read': final String? read}:
          if (File(state).existsSync()) File(state).deleteSync();
          if (text != null) put(state, text);
          expect(readPushedHash(state, target: 't'), read, reason: text);
        case {'written': final String written}:
          expect(writePushedHash(state, 'abc', target: 'né'), isTrue);
          expect(File(state).readAsStringSync(), written);
          expect(File(state).statSync().mode & 0x1ff, 0x180);
        default:
          fail('bad row $row');
      }
    }
    expect(log, isNotEmpty);
  });

  test('a write that cannot happen is only logged', () {
    final log = catchLog();
    final files = tempHome();
    put('${files.home}/.local', 'a file where the folder should be');
    final state = pushStateFile(files);
    expect(writePushedHash(state, 'abc', target: 't'), isFalse);
    expect(writeLocalSnapshot(localSnapshotFile(files), {}), isFalse);
    expect(log, hasLength(2));
  });
}
