/// Does the exercise screen hold on a real i3, and does it let go?
///
///     dart build cli -t bin/exercise_hold.dart -o build/hold
///     dart tool/verify_exercise_hold.dart
///
/// A hidden desktop, the built `exercise_hold`, a stand-in page and a stand-in
/// Claude that tries to break out. One line per check; exit 1 if any failed.
library;

import 'dart:io';

import 'src/hidden_desk.dart';

Future<void> main() => runChecks([
  (desk) async => [...await _holds(desk), ...await _tutor(desk)],
]);

const Place _inSight = ('exercise', true);
const Place _aside = ('held', false);

Future<List<Check>> _holds(Desk desk) async {
  final ready = desk.run([holdProgram, '--check']) == 0;
  final hold = await desk.hold(['--url', url]);
  final seen = <Check>[
    ('--check says ready', ready),
    ('takes the screen', await desk.waitHeld()),
  ];
  await pause(2000);
  final out = File('${desk.scratch}/out').readAsStringSync();
  seen.add(('Claude cannot reach out', out == 'asked: /leetcode $url\n'));
  await desk.keys(['super+2', 'super+shift+q', 'ctrl+w', 'alt+F4']);
  seen.add(('shortcuts are dead', desk.held()));
  await desk.start(['xterm', '-title', 'stranger', '-e', 'sleep', '600']);
  await pause(2000);
  final aside = desk.windows()['stranger'] == _aside;
  seen.add(('a new window goes aside', aside && desk.held()));
  for (final what in [
    'reload',
    'fullscreen disable',
    'workspace 7',
    'mode "default"',
  ]) {
    desk.i3([what]);
    await pause(200);
    seen.add(('back after: $what', await desk.waitHeld(3)));
  }
  for (final title in ['LeetCode', 'Claude', 'LeetCode']) {
    desk.i3(['[title="$title"] kill']);
    await pause(500);
    seen.add(('$title opens again', await desk.waitHeld()));
  }
  seen.addAll(await _tabs(desk));
  await desk.keys(['super+ctrl+shift+Escape']);
  seen.add(('the chord does nothing while held', await desk.waitHeld(3)));
  hold.kill();
  seen
    ..add(('lets go on SIGTERM', await endsWell(hold) && !desk.held()))
    ..add((
      'nothing is fullscreen',
      desk.windows().values.every((place) => !place.$2),
    ));
  desk.i3(['[title="LeetCode"] kill']);
  final second = await desk.hold(['--url', url]);
  seen.add(('takes it again', await desk.waitHeld()));
  await desk.keys(['ctrl+t']);
  await pause(3000);
  final behind = desk.windows()['1.'] == _aside;
  await second.stdin.close();
  seen.add((
    'lets go when the lock dies',
    await endsWell(second) && !desk.held(),
  ));
  await pause(1000);
  final now = desk.windows();
  seen.add((
    '... the page is in sight again, the extra tab is gone',
    behind && now['1.'] == const ('1', false) && !now.containsKey('Search'),
  ));
  desk.i3(['[title="LeetCode"] kill']);
  final third = await desk.hold(['--url', url]);
  await desk.waitHeld();
  third.kill(ProcessSignal.sigkill);
  await third.exitCode;
  await desk.keys(['super+ctrl+shift+Escape']);
  seen.add(('killed: the chord is the way out', desk.mode() == 'default'));
  return seen;
}

/// `--tutor`: a tutor that is already open takes the route.
///
/// The first window of the stand-in closes itself after a second, as the real
/// one does then; every later one stays.
Future<List<Check>> _tutor(Desk desk) async {
  final count = '${desk.scratch}/started';
  desk.env['EXERCISE_TUTOR'] = desk.script('tutor', '''
echo \$2 >>$count
[ \$(wc -l <$count) = 1 ] && s=1 || s=600
exec xterm -class tutor -title New -e sleep \$s''');
  // Whether [name] is the one window of the tutor, and at [place].
  bool only(String name, Place place) {
    final found = desk.windows()
      ..removeWhere((k, _) => k != 'Old' && k != 'New');
    return found.length == 1 && found[name] == place;
  }

  desk.i3(['workspace 1']);
  await desk.start([
    ...['xterm', '-class', 'tutor', '-title', 'Old', '-e', 'sleep', '600'],
  ]);
  await pause(1000);
  final hold = await desk.hold(['--tutor', '/learn/ts/arrays']);
  await pause(4000);
  final seen = <Check>[
    ('the open tutor takes the screen', only('Old', _inSight)),
    (
      '... and got the route once',
      File(count).readAsStringSync() == '/learn/ts/arrays\n',
    ),
  ];
  await desk.keys(['super+2', 'super+shift+q', 'ctrl+w', 'alt+F4']);
  seen.add(('... and shortcuts are dead', only('Old', _inSight)));
  desk.i3(['[title="Old"] kill']);
  await pause(3000);
  seen.add(('a closed tutor opens again', only('New', _inSight)));
  await hold.stdin.close();
  seen.add((
    'the lock dies: the tutor stays, the PC is free',
    await endsWell(hold) && only('New', const ('1', false)),
  ));
  return seen;
}

/// Ctrl+T turns between LeetCode and the extra tab, left of Claude.
Future<List<Check>> _tabs(Desk desk) async {
  final seen = <Check>[('the page is left of Claude', _left(desk) == '1.')];
  for (final (front, back) in [
    ('Search', '1.'),
    ('1.', 'Search'),
    ('Search', '1.'),
  ]) {
    await desk.keys(['ctrl+t']);
    await pause(3000);
    final now = desk.windows();
    final passed =
        now[front] == _inSight &&
        now['Claude'] == _inSight &&
        now[back] == _aside &&
        _left(desk) == front;
    seen.add(('Ctrl+T: $front in front', passed));
    if (!passed) stdout.writeln('  not turned: $now ${_left(desk)}');
  }
  desk.i3(['[title="Search"] kill']);
  await pause(1000);
  return [
    ...seen,
    (
      'the extra tab is closed: LeetCode is back',
      await desk.waitHeld(3) && _left(desk) == '1.',
    ),
  ];
}

/// The first word of the title at the left edge of the held screen.
String? _left(Desk desk) {
  int x(Node node) => (node['rect'] as Node)['x'] as int;
  final held = [
    for (final (node, (space, _)) in desk.tree())
      if (space == 'exercise') node,
  ]..sort((a, b) => x(a).compareTo(x(b)));
  return held.isEmpty ? null : Desk.word(held.first);
}
