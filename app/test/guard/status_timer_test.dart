import 'dart:io';

import 'package:leetcode_guard/guard/status_timer.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('reads the answers of systemctl as Python does', () async {
    for (final row in golden('error_timer').cast<Map<String, dynamic>>()) {
      final answers = (row['answers'] as List<dynamic>).cast<String?>();
      final asked = <List<String>>[];
      final status = await gatherTimer(
        run: (arguments) async {
          asked.add(arguments);
          return answers[arguments.first == 'is-enabled' ? 0 : 1];
        },
      );
      expect(asked, row['asked']);
      expect([status.enabled, status.nextFire, status.detail], row['status']);
    }
  });

  test('gives what the program printed, whatever its exit code', () async {
    expect(
      await runSystemctl(['is-enabled', 'x'], program: '/bin/echo'),
      '--user is-enabled x\n',
    );
  });

  test('a missing or hanging program is no answer', () async {
    final log = catchLog();
    final home = tempHome().home;
    expect(await runSystemctl([], program: '$home/none'), isNull);
    put('$home/hang', '#!/bin/sh\nexec sleep 30\n');
    Process.runSync('chmod', ['+x', '$home/hang']);
    expect(
      await runSystemctl(
        [],
        program: '$home/hang',
        timeout: const Duration(milliseconds: 100),
      ),
      isNull,
    );
    expect(log, hasLength(2));
  });
}
