import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/hold/hold_commands.dart';

const _kUrl = 'https://leetcode.com/problems/two-sum/';

void main() {
  test('the page opens in a new window of the everyday browser', () {
    expect(pageCommand(_kUrl, const {}).skip(5), [
      'helium-browser',
      '--new-window',
      _kUrl,
    ]);
    expect(
      pageCommand(_kUrl, const {'EXERCISE_BROWSER': 'other'}),
      contains('other'),
    );
  });

  test('the tutor opens on the route', () {
    const route = '/learn/ts/arrays';
    expect(tutorCommand(route, const {'HOME': '/home/x'}).skip(5), [
      '/home/x/.local/bin/tutor',
      '--route',
      route,
    ]);
    expect(
      tutorCommand(route, const {'EXERCISE_TUTOR': 'other'}),
      contains('other'),
    );
  });

  test('all run in a scope of their own', () {
    for (final command in [
      pageCommand(_kUrl, const {}),
      coachCommand(_kUrl, const {}),
      tutorCommand('/learn/ts/arrays', const {}),
    ]) {
      expect(command.take(3), ['systemd-run', '--user', '--scope']);
    }
  });

  test('Claude gets the exercise and no way to the desktop', () {
    final command = coachCommand(_kUrl, const {
      'HOME': '/home/x',
      'XDG_RUNTIME_DIR': '/run/user/1',
      'XAUTHORITY': '/home/x/cookie',
      'EXERCISE_COACH_DIR': '/home/x/leetcode',
    });
    final line = command.join(' ');
    expect(command.last, '/leetcode $_kUrl');
    expect(line, contains('-class $kCoachClass'));
    expect(line, contains('/home/x/.local/bin/claude'));
    expect(line, contains('--chdir /home/x/leetcode'));
    expect(line, contains('--tmpfs /run/user/1'));
    expect(line, contains('--ro-bind /dev/null /home/x/cookie'));
    expect(line, contains('--unshare-pid'));
    for (final name in ['DISPLAY', 'I3SOCK', 'DBUS_SESSION_BUS_ADDRESS']) {
      expect(line, contains('--unsetenv $name'));
    }
  });

  test('text copied on the page can be pasted to Claude', () {
    final command = coachCommand(_kUrl, const {});
    final keys = command[command.indexOf('-xrm') + 1];
    expect(command.indexOf('-xrm'), lessThan(command.indexOf('-e')));
    expect(keys, contains('Ctrl <Key>V: insert-selection(CLIPBOARD)'));
    expect(keys, contains('Ctrl Shift <Key>C: copy-selection(CLIPBOARD)'));
    // xterm wants the two characters, not a line break.
    expect(keys, allOf(contains(r'\n'), isNot(contains('\n'))));
  });

  group('a full session', () {
    late Directory home;
    late File claude;

    setUp(() {
      home = Directory.systemTemp.createTempSync('coach_loop_');
      // Notes its arguments; the first run asks for a next one, as the
      // launcher does at the context cap.
      claude = File('${home.path}/claude')
        ..writeAsStringSync(r'''
#!/bin/sh
{ pwd; printf '%s\n' "$@"; echo ---; } >>"$HOME/runs"
[ -e "$HOME/full" ] || exit 0
rm "$HOME/full"
printf '%s\n' "$HOME/next" --name cont 'Implement a file.md' >"$CC_CONTINUE_INPLACE"
''');
      Process.runSync('chmod', ['+x', claude.path]);
      Directory('${home.path}/next').createSync();
    });
    tearDown(() => home.deleteSync(recursive: true));

    List<String> runs() {
      final result = Process.runSync(
        'sh',
        ['-c', kCoachLoop, 'coach', claude.path, '/leetcode $_kUrl'],
        environment: {'HOME': home.path},
        workingDirectory: home.path,
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return File('${home.path}/runs').readAsStringSync().split('---\n')
        ..removeLast();
    }

    test('is followed by the next one in the same terminal', () {
      File('${home.path}/full').createSync();
      final [first, next] = runs();
      expect(first, '${home.path}\n/leetcode $_kUrl\n');
      expect(next, '${home.path}/next\n--name\ncont\nImplement a file.md\n');
      expect(
        Directory('${home.path}/.claude/cache/cc-continue/inplace').listSync(),
        isEmpty,
      );
    });

    test('has the flags of the usual claude', () {
      final lean = '${home.path}/.claude/min-system-prompt.txt';
      final mcp = '${home.path}/.claude/mcp-always/servers.json';
      File(lean).createSync(recursive: true);
      File(mcp).createSync(recursive: true);
      File('${home.path}/full').createSync();
      final flags =
          '--mcp-config\n$mcp\n--strict-mcp-config\n'
          '--system-prompt-file\n$lean\n';
      final [first, next] = runs();
      expect(first, contains('$flags/leetcode'));
      expect(next, contains('$flags--name'));
    });

    test('that just ends closes the terminal', () {
      expect(runs(), hasLength(1));
    });
  });

  test('works with an empty environment', () {
    final line = coachCommand(_kUrl, const {}).join(' ');
    expect(line, contains('--ro-bind /dev/null //.Xauthority'));
    expect(line, isNot(contains('--tmpfs /run')));
  });
}
