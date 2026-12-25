import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/study_restart.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

final _day = Day(2026, 12, 25);

StudyMarker _in(String? base) => StudyMarker({'XDG_RUNTIME_DIR': ?base});

void main() {
  test('keeps the marker as Python does', () {
    catchLog();
    for (final row in golden('study_markers').cast<Map<String, dynamic>>()) {
      final base = row['base'] == 'set'
          ? tempHome().home
          : row['base'] as String?;
      final marker = _in(base);
      final content = row['content'] as String?;
      if (content != null) {
        File(marker.path!)
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(latin1.encode(content));
      }
      final read = marker.read(_day);
      marker.clear();
      final path = marker.path;
      final gone = path == null || !File(path).existsSync();
      final written = marker.write(_day);
      expect(
        [read, gone, written, if (written) File(path!).readAsStringSync()],
        [
          row['read'],
          row['gone'],
          row['written'],
          if (row['written'] == true) row['text'],
        ],
        reason: '$row',
      );
    }
  });

  test('a file system that refuses costs only the resume', () {
    final log = catchLog();
    final home = tempHome().home;
    put('$home/leetcode-guard', 'a file where the folder should be');
    expect(_in(home).write(_day), isFalse);
    expect(log.single, contains('could not write'));

    final other = tempHome().home;
    final marker = _in(other);
    put('${marker.path}/inside', '');
    expect(marker.read(_day), isFalse);
    expect(log.last, contains('unreadable'));
    marker.clear();
    expect(log.last, contains('could not remove'));
  });

  test('takes the folder from the process by default', () {
    final base = Platform.environment['XDG_RUNTIME_DIR'];
    expect(
      StudyMarker().path,
      base == null ? null : '$base/leetcode-guard/study.json',
    );
  });
}
