import 'dart:io';

import 'package:test/test.dart';

import '../support/script_box.dart';

void main() {
  late String home;
  setUp(() => home = tempHome());

  /// Runs run.sh from a copy; also gives what the guard was asked.
  Future<(Ended, String)> runSh(
    List<String> args, {
    Map<String, String> env = const {},
  }) async {
    for (final name in ['run.sh', 'install.sh']) {
      copyScript(name, '$home/repo');
    }
    Directory('$home/repo/scripts').createSync();
    fakeGuard(home);
    final ended = await run(
      ['/bin/bash', '$home/repo/run.sh', ...args],
      env: {
        'HOME': home,
        'PATH': '/usr/bin:/bin',
        'GUARD_LOG': '$home/guard.log',
        'INSTALL_BUILD': fakeBuild(home),
        ...env,
      },
    );
    return (ended, read('$home/guard.log'));
  }

  test('it builds the guard, then shows the status', () async {
    final (ended, asked) = await runSh([]);
    expect(ended.code, 0, reason: ended.err);
    expect(asked, 'guard --status\n');
    expect(File('$home/build.log').existsSync(), isTrue);
  });

  test('--no-install builds nothing', () async {
    final (ended, asked) = await runSh(['--no-install']);
    expect(ended.code, 0, reason: ended.err);
    expect(asked, 'guard --status\n');
    expect(File('$home/build.log').existsSync(), isFalse);
  });

  group('the window', () {
    late Map<String, String> env;
    setUp(() {
      putProgram(
        '$home/launch_app.sh',
        '#!/bin/bash\necho launched >> "\$APP_CALLS"\n',
      );
      env = {
        // Nothing serves this display, so wmctrl finds no window.
        'DISPLAY': ':nonexistent',
        'RUN_APP_LAUNCHER': '$home/launch_app.sh',
        'APP_CALLS': '$home/app.calls',
      };
    });

    /// The launcher runs detached: its line may come a little later.
    Future<String> launched({int tries = 50}) async {
      for (var i = 0; i < tries && read('$home/app.calls').isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      return read('$home/app.calls');
    }

    test('opens after the status', () async {
      final (ended, asked) = await runSh(['--no-install'], env: env);
      expect(ended.code, 0, reason: ended.err);
      expect(asked, 'guard --status\n');
      expect(await launched(), 'launched\n');
      expect(ended.out, contains('app: opening the status window'));
    });

    test('opens when locked, and the exit code stays', () async {
      // --status ends with 1 when locked; `set -e` must not skip the window.
      final (ended, _) = await runSh(
        ['--no-install'],
        env: {...env, 'GUARD_EXIT': '1'},
      );
      expect(ended.code, 1);
      expect(await launched(), 'launched\n');
    });

    test('stays away with --no-gui', () async {
      final (ended, asked) = await runSh([
        '--no-install',
        '--no-gui',
      ], env: env);
      expect(ended.code, 0, reason: ended.err);
      expect(asked, 'guard --status\n');
      expect(await launched(tries: 6), isEmpty);
    });

    test('is skipped with a note where there is no display', () async {
      final (ended, _) = await runSh([
        '--no-install',
      ], env: env..remove('DISPLAY'));
      expect(ended.code, 0, reason: ended.err);
      expect(ended.out, contains('app: no X display'));
      expect(await launched(tries: 6), isEmpty);
    });
  });
}
