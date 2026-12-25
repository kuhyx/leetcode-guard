import 'dart:io';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/harvest_run.dart';
import 'package:leetcode_guard/guard/instance.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'status2_home.dart';

/// A LeetCode that lists [solves]; null cannot be reached.
Asker _leetCode(int? solves, void Function() asked) => (
  post: (query, variables) async {
    if (variables.containsKey('titleSlug')) {
      return const Answer(
        data: {
          'question': {'difficulty': 'Medium'},
        },
      );
    }
    asked();
    if (solves == null) return const Answer(transportError: 'no route');
    final stamp = DateTime.utc(2026, 12, 24, 11, 30, 1);
    final base = stamp.millisecondsSinceEpoch ~/ 1000 - 600;
    return Answer(
      data: {
        'recentAcSubmissionList': [
          for (var n = 1; n <= solves; n++)
            {
              'id': '$n',
              'title': 'problem-$n',
              'titleSlug': 'problem-$n',
              'timestamp': '${base + n}',
            },
        ],
      },
    );
  },
  signIn: const SignIn('signed out'),
  username: 'nobody',
);

String? _textOf(String path) =>
    File(path).existsSync() ? File(path).readAsStringSync() : null;

void main() {
  test('a harvest answers and writes what Python does', () async {
    final noon = DateTime.utc(2026, 12, 24, 11, 30);
    final offset = noon.toLocal().timeZoneOffset.inMinutes;
    final rows = golden('status2_harvest')
        .cast<Json>()
        .where((row) => row['offset'] == offset)
        .toList();
    expect(rows, isNotEmpty);
    for (final (index, row) in rows.indexed) {
      catchLog();
      final home = homeOf(row);
      final stamp = '${home.home}/night-stamp';
      if (row['stamp'] case final String text) put(stamp, text);
      final held = switch (row['held']) {
        final String name => takeInstance(home.data('$name.lock')),
        _ => null,
      };
      final armed = <Object?>[];
      final line = await runHarvest(
        home,
        paths: pathsOf(home),
        key: goldenKey,
        clock: () => DateTime.fromMicrosecondsSinceEpoch(
          row['now']! as int,
          isUtc: true,
        ),
        open: (_) => _leetCode(row['solves'] as int?, () {
          if (row['arm'] == true) {
            armed.add(takeInstance(home.data('instance.lock')));
          }
        }),
        nightStamp: stamp,
      );
      held?.release();
      expect(line, row['line'], reason: 'row $index');
      for (final MapEntry(:key, :value) in (row['after']! as Json).entries) {
        expect(
          _textOf(home.data('$key.json')),
          value,
          reason: 'row $index: $key',
        );
      }
    }
    // The maker must have found homes where theory pays.
    expect(
      rows.where((row) => '${row['line']}'.contains('theory credited')),
      isNotEmpty,
    );
  });

  test('a lock file that cannot be opened counts as held', () {
    final log = catchLog();
    final home = tempHome();
    put('${home.home}/file', 'not a folder');
    expect(lockIsUp('${home.home}/file/instance.lock'), isTrue);
    expect(log.single, startsWith('cannot open '));
  });

  test('a free instance lock is not kept', () {
    final path = tempHome().data('instance.lock');
    expect(lockIsUp(path), isFalse);
    final lock = takeInstance(path);
    expect(lock, isNotNull);
    lock!.release();
  });
}
