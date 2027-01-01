import 'dart:io';

import 'package:leetcode_guard/guard/tray.dart';
import 'package:test/test.dart';

const _shown = 'LOCKED - solve 1 problem';

void main() {
  late Directory home;
  late List<List<String>> asked;
  late List<List<String>> started;

  setUp(() {
    home = Directory.systemTemp.createTempSync('tray');
    asked = [];
    started = [];
  });
  tearDown(() => home.deleteSync(recursive: true));

  Tray tray({
    Map<String, String> said = const {'--summary': _shown},
    Set<String> broken = const {},
  }) => Tray(
    home.path,
    ask: (command) async {
      asked.add(command);
      if (broken.any(command.contains)) throw const OSError('broken');
      return said[command.last] ?? '';
    },
    launch: (command) async {
      if (broken.contains('launch')) throw const OSError('no bash');
      started.add(command);
    },
  );
  void install(Tray tray) => File(tray.launcher).createSync(recursive: true);

  for (final (state, icon) in [
    ('ok', 'user-available'),
    ('warn', 'user-away'),
    ('lock', 'user-busy'),
    ('', 'user-away'),
    ('new', 'user-away'),
  ]) {
    test('the state "$state" shows $icon', () async {
      final it = tray(said: {'--state': state, '--summary': _shown});
      final look = await it.look();
      expect(look.icon, icon);
      expect(look.tooltip, _shown);
      expect([for (final line in look.menu) line.id], ['refresh', 'quit']);
      expect(asked.first, [
        '${home.path}/.local/lib/leetcode-guard/current/bin/leetcode-guard',
        'status-cli',
        '--state',
      ]);
    });
  }

  test('a guard that does not run shows a warning', () async {
    final look = await tray(broken: {'status-cli'}).look();
    expect((look.icon, look.tooltip), ('user-away', unavailable));
  });

  test('a click starts the app and runs nothing else', () async {
    final it = tray();
    install(it);
    await it.open();
    expect(started, [
      ['/bin/bash', it.launcher],
    ]);
    expect(asked, isEmpty);
    expect(File('tool/leetcode_guard_app.sh').existsSync(), isTrue);
  });

  test('without the launcher the summary is a notification', () async {
    await tray().open();
    expect(started, isEmpty);
    expect(asked.last.first, '/usr/bin/notify-send');
    expect(asked.last.sublist(2), [trayName, _shown]);
  });

  test('a launcher that does not start falls back too', () async {
    final it = tray(said: {}, broken: {'launch'});
    install(it);
    await it.open();
    expect(asked.last.last, unavailable);
  });

  test('a notification that fails ends nothing', () async {
    await tray(broken: {'/usr/bin/notify-send'}).open();
    expect(asked, hasLength(2));
  });

  test('a program is asked, and one that is missing throws', () async {
    expect(await askProgram(['/bin/echo', 'a b ']), 'a b');
    await expectLater(
      askProgram(['${home.path}/none']),
      throwsA(isA<ProcessException>()),
    );
  });

  test('a started program lives on its own', () async {
    final made = File('${home.path}/made');
    await launchProgram(['/usr/bin/touch', made.path]);
    while (!made.existsSync()) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  });
}
