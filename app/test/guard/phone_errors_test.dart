import 'dart:io';

import 'package:leetcode_guard/guard/phone_errors.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

// The golden times are written in UTC; the status shows local ones.
String _local(String line) =>
    line.replaceFirstMapped(RegExp(r'^  (\d{4}-\d\d-\d\d \d\d:\d\d)'), (match) {
      final here = DateTime.parse('${match[1]}Z').toLocal();
      return '  ${here.toString().substring(0, 16)}';
    });

void main() {
  test('parses, mirrors and shows as Python does', () {
    final log = catchLog();
    final files = tempHome();
    final path = phoneErrorsFile(files);
    final now = DateTime.utc(2026, 12, 25, 12);
    for (final row in golden('phone_errors')) {
      switch (row) {
        case {
          'raw': final Object? raw,
          'mirror': final String mirror,
          'keys': final List<Object?> keys,
          'lines': final List<Object?> lines,
        }:
          final errors = parsePhoneErrors(raw);
          expect([for (final error in errors) error.key], keys);
          final notified = {'é|b', 'a|z', 'a|a'};
          expect(writePhoneMirror(path, errors, notified), isTrue);
          expect(File(path).readAsStringSync(), mirror, reason: '$raw');
          expect(phoneErrorLines(path, now), [
            for (final line in lines) _local(line! as String),
          ], reason: '$raw');
        case {
          'file': final String? text,
          'errors': final int errors,
          'notified': final List<Object?> notified,
        }:
          if (File(path).existsSync()) File(path).deleteSync();
          if (text != null) put(path, text);
          final (read, keys) = readPhoneMirror(path);
          expect(read, hasLength(errors), reason: text);
          expect(keys.toList()..sort(), notified, reason: text);
        default:
          fail('bad row $row');
      }
    }
    expect(log, isNotEmpty);
  });

  test('a time without a zone, or no time at all, is left out', () {
    final log = catchLog();
    final path = phoneErrorsFile(tempHome());
    final errors = parsePhoneErrors({
      'd': {
        'errors': [
          for (final last in [
            '2026-12-25T10:00:00',
            '2026-13-01T10:00:00Z',
            '2026-12-25T25:00Z',
            '2026-12-25T10:00+24:00',
          ])
            {'message': 'm', 'last_seen': last, 'count': 1},
        ],
      },
    });
    writePhoneMirror(path, errors, {});
    expect(phoneErrorLines(path, DateTime.utc(2026, 12, 25, 12)), isEmpty);
    expect(log, hasLength(4));
  });

  test('a mirror that cannot be written is only logged', () {
    final log = catchLog();
    final files = tempHome();
    put('${files.home}/.local', 'a file where the folder should be');
    expect(writePhoneMirror(phoneErrorsFile(files), [], {}), isFalse);
    expect(log, hasLength(1));
  });
}
