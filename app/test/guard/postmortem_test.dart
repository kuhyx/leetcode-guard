import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/postmortem_progress.dart';
import 'package:leetcode_guard/guard/postmortem_rows.dart';
import 'package:leetcode_guard/guard/postmortem_view.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('the reports are read, capped and served as Python does', () {
    catchLog();
    for (final (index, row) in golden(
      'postmortem_reports',
    ).cast<Json>().indexed) {
      final tutor = tempHome().tutor;
      for (final MapEntry(:key, :value) in (row['files']! as Json).entries) {
        put('$tutor/postmortems/$key', value!);
      }
      expect(
        jsonEncode(postmortemsPayload(tutor)),
        jsonEncode(row['payload']),
        reason: 'row $index',
      );
      for (final MapEntry(:key, :value) in (row['snapshot']! as Json).entries) {
        expect(
          jsonEncode(snapshotPostmortems(tutor, maxBytes: int.parse(key))),
          jsonEncode(value),
          reason: 'row $index, $key bytes',
        );
      }
    }
  });

  test('the progress is shaped as Python shapes it', () {
    catchLog();
    for (final row in golden('postmortem_progress').cast<Json>()) {
      final tutor = tempHome().tutor;
      if (row['text'] case final String text) {
        put('$tutor/postmortems/progress.json', text);
      }
      expect(
        jsonEncode(readProgress(tutor)),
        jsonEncode(row['progress']),
        reason: '${row['text']}',
      );
    }
  });

  test('text is cut by code point', () {
    for (final row in golden('postmortem_clip').cast<Json>()) {
      expect(clip(row['text'], 3), row['clip']);
    }
  });

  test('a progress file that is a folder is logged', () {
    final tutor = tempHome().tutor;
    Directory('$tutor/postmortems/progress.json').createSync(recursive: true);
    final log = catchLog();
    expect(readProgress(tutor), isNull);
    expect(log.first, contains('no plain file'));
  });
}
