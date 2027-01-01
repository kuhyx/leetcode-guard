import 'dart:io';

import 'package:test/test.dart';

import '../support/script_box.dart';

const _steps = ['link_leetcode_coach.sh', 'install_nudge_extension.sh'];
const _stubbed = [
  'ensure_hmac_key',
  'install_units',
  'install_coach_relay',
  'install_tray',
];

void main() {
  late String home;
  setUp(() => home = tempHome());

  /// Runs [call] after install.sh is sourced from a copy of the checkout.
  Future<Ended> sourced(
    String call, {
    List<String> args = const [],
    Map<String, String> env = const {},
  }) {
    copyScript('install.sh', '$home/repo');
    return run(
      [
        '/bin/bash',
        '-c',
        'source "\$1"; shift; $call',
        'bash',
        '$home/repo/install.sh',
        ...args,
      ],
      env: {
        'HOME': home,
        'PATH': '/usr/bin:/bin',
        'INSTALL_BUILD': fakeBuild(home),
        ...env,
      },
    );
  }

  /// The real `main`; the steps that change systemd, i3 or the browser only
  /// say that they ran.
  Future<(Ended, List<String>)> install({
    List<String> args = const [],
    Map<String, String> env = const {},
  }) async {
    final log = '$home/steps.log';
    for (final name in _steps) {
      putProgram(
        '$home/repo/scripts/$name',
        '#!/bin/bash\necho $name >> "$log"\n',
      );
    }
    final stubs = [
      for (final name in _stubbed) '$name() { echo $name >> "$log"; }; ',
    ].join();
    final ended = await sourced('${stubs}main "\$@"', args: args, env: env);
    final ran = read(log).trim();
    return (ended, ran.isEmpty ? <String>[] : ran.split('\n'));
  }

  test('every step runs after the build', () async {
    final (ended, steps) = await install();
    expect(ended.code, 0, reason: ended.err);
    expect(steps, [_steps.first, ..._stubbed, _steps.last]);
    expect(
      Link('$home/.local/bin/leetcode-guard').targetSync(),
      '$home/$liveGuard',
    );
  });

  for (final args in [
    <String>[],
    ['--force'],
  ]) {
    test('the build gets "${args.join()}"', () async {
      final (ended, _) = await install(args: args);
      expect(ended.code, 0, reason: ended.err);
      expect(read('$home/build.log').trim(), args.join());
    });
  }

  test('a failed build stops the install', () async {
    final (ended, steps) = await install(env: {'BUILD_EXIT': '1'});
    expect(ended.code, isNot(0));
    expect(ended.err, contains('did not build'));
    expect(steps, isEmpty);
  });

  test('an unknown argument is refused', () async {
    // A typo of --force must not look like a forced build.
    final (ended, steps) = await install(args: ['--forse']);
    expect(ended.code, isNot(0));
    expect(ended.err, contains('--forse'));
    expect(steps, isEmpty);
    expect(File('$home/build.log').existsSync(), isFalse);
  });

  group('the tray in the i3 config', () {
    const exec = 'exec --no-startup-id';
    late String config;
    late String line;
    setUp(() {
      config = '$home/.config/i3/config';
      line =
          '$exec '
          '$home/.local/lib/leetcode-guard/current/cli/bin/leetcode_guard_tray';
    });

    Future<void> installTray() async {
      final ended = await sourced('install_tray');
      expect(ended.code, 0, reason: ended.err);
    }

    test('takes the place of the Python one, once', () async {
      put(config, 'a\n$exec /usr/bin/python3 /x/leetcode_guard_tray.py\nb\n');
      await installTray();
      await installTray();
      expect(read(config), 'a\n$line\nb\n');
    });

    test('is added when there is none', () async {
      put(config, 'a\n');
      await installTray();
      await installTray();
      expect(read(config), startsWith('a\n'));
      expect(line.allMatches(read(config)), hasLength(1));
    });

    test('a config that is a link stays a link', () async {
      put('$home/dotfiles/config', '$exec python3 /x/leetcode_guard_tray.py\n');
      link(config, '$home/dotfiles/config');
      await installTray();
      expect(FileSystemEntity.isLinkSync(config), isTrue);
      expect(read('$home/dotfiles/config'), '$line\n');
    });

    test('without i3 nothing is written', () async {
      await installTray();
      expect(File(config).existsSync(), isFalse);
    });
  });
}
