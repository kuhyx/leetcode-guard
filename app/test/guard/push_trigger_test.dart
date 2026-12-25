import 'dart:io';

import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('builds the command as Python does', () {
    for (final row in golden('push_trigger')) {
      if (row case {
        'runner': final String? runner,
        'command': final List<Object?> command,
      }) {
        expect(pushCommand(program: ['guard'], which: (_) => runner), command);
      } else {
        fail('bad row $row');
      }
    }
    expect(pushCommand(which: (_) => null), [
      Platform.resolvedExecutable,
      '--push-snapshot',
    ]);
  });

  test('finds only a file that can be run', () {
    final files = tempHome();
    put('${files.home}/a/tool', 'not executable');
    put('${files.home}/b/tool', 'runs');
    Process.runSync('chmod', ['+x', '${files.home}/b/tool']);
    final path = {'PATH': ':${files.home}/a:${files.home}/b'};
    expect(findProgram('tool', path), '${files.home}/b/tool');
    expect(findProgram('none', path), isNull);
    expect(findProgram('tool', {}), isNull);
  });

  test('only the production ledger publishes', () async {
    final log = catchLog();
    final files = tempHome();
    final spawned = <List<String>>[];
    Future<void> spawn(List<String> command) async => spawned.add(command);
    expect(await requestPush('/tmp/demo.json', files, spawn: spawn), isFalse);
    expect(spawned, isEmpty);
    expect(await requestPush(files.ledger, files, spawn: spawn), isTrue);
    expect(spawned.single.last, '--push-snapshot');
    expect(log, isEmpty);
  });

  test('starts the command and does not wait', () async {
    final log = catchLog();
    final files = tempHome();
    final mark = File('${files.home}/ran');
    expect(
      await requestPush(files.ledger, files, command: ['touch', mark.path]),
      isTrue,
    );
    for (var tries = 0; tries < 200 && !mark.existsSync(); tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(mark.existsSync(), isTrue);
    expect(
      await requestPush(files.ledger, files, command: ['/no/such/program']),
      isFalse,
    );
    expect(log.single, startsWith('could not request a snapshot push'));
  });
}
