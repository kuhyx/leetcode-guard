import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('writes the signs as Python does', () {
    for (final row in golden('glyphs').cast<Json>()) {
      if (row case {'signs': final Json signs}) {
        final source = File('lib/guard/glyphs.dart').readAsStringSync();
        final own = {
          for (final match in RegExp(
            r"static const (\w+) = '(.*)';",
          ).allMatches(source))
            match[1]!: match[2],
        };
        String camel(String name) => name.toLowerCase().replaceAllMapped(
          RegExp('_(.)'),
          (match) => match[1]!.toUpperCase(),
        );
        expect(own, {
          for (final MapEntry(:key, :value) in signs.entries) camel(key): value,
        });
      } else if (row case {'dots': final int count}) {
        expect(dots(count), row['text']);
      } else {
        expect(
          problemMark(
            row['difficulty']! as String,
            row['rate']! as double,
            waits: row['waits']! as bool,
            delayed: row['delayed']! as bool,
          ),
          row['text'],
          reason: '$row',
        );
      }
    }
  });

  test('reads the LeetCode name as Python does', () {
    final log = catchLog();
    final path = tempHome().config('username');
    for (final row in golden('usernames').cast<Json>()) {
      if (row['file'] case final String text) put(path, text);
      expect(loadUsername(path), row['name'], reason: '$row');
    }
    File(path).deleteSync();
    Directory(path).createSync();
    expect(loadUsername(path), defaultUsername);
    File('$path.bad').createSync();
    Process.runSync('chmod', ['000', '$path.bad']);
    expect(loadUsername('$path.bad'), defaultUsername);
    expect(log, contains(contains('cannot read the username')));
  });

  test('a client has the cookies and the name of the settings', () {
    final files = tempHome();
    put(files.config('username'), 'kuhy');
    put(files.config('cookies.json'), {
      'LEETCODE_SESSION': 's',
      'csrftoken': 'c',
    });
    final asker = openLeetCode(files);
    expect(asker.username, 'kuhy');
    expect(asker.signIn.cookies, (session: 's', csrf: 'c'));
  });
}
