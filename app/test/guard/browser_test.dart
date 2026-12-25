import 'dart:io';

import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

class _Ended implements Process {
  @override
  Future<int> get exitCode => Future.syncValue(7);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// No test starts a program: this only keeps what it was told.
class _Spawned {
  final commands = <List<String>>[];

  Future<Child> call(List<String> command) async {
    commands.add(command);
    return Child();
  }
}

String? Function(String) _has(List<String> names) =>
    (name) => names.contains(name) ? '/bin/$name' : null;

void _installTutor(GuardFiles home, String mode) {
  final path = '${home.home}/.local/bin/tutor';
  put(path, 'fake');
  Process.runSync('/bin/chmod', [mode, path]);
}

void main() {
  test('takes the first opener there is', () {
    expect(findOpener(which: _has(['firefox', 'xdg-open'])), '/bin/xdg-open');
    expect(findOpener(which: _has(['firefox'])), '/bin/firefox');
    expect(findOpener(which: _has([])), isNull);
  });

  test('opens the url in a scope of its own when it can', () async {
    catchLog();
    final spawn = _Spawned();
    final scoped = await launch(
      'https://x/p',
      spawn: spawn.call,
      which: _has(['systemd-run', 'x-www-browser']),
    );
    expect(spawn.commands.single, [
      '/bin/systemd-run',
      '--user',
      '--scope',
      '--collect',
      '--quiet',
      '/bin/x-www-browser',
      'https://x/p',
    ]);
    expect(scoped.ok, isTrue);
    expect(scoped.reason, 'opened with /bin/x-www-browser');
    expect(scoped.command, spawn.commands.single);
    expect(scoped.child!.poll(), isNull);

    await launch('u', spawn: spawn.call, which: _has(['xdg-open']));
    expect(spawn.commands.last, ['/bin/xdg-open', 'u']);
  });

  test('says why nothing was opened', () async {
    final log = catchLog();
    final none = await launch('u', which: _has([]));
    expect(none.ok, isFalse);
    expect(
      none.reason,
      'no browser launcher found (tried xdg-open, x-www-browser, firefox)',
    );

    final refused = await launch(
      'u',
      spawn: (command) async => throw const ProcessException('x', []),
      which: _has(['xdg-open']),
    );
    expect(refused.ok, isFalse);
    expect(refused.reason, startsWith('/bin/xdg-open could not be started: '));
    expect(refused.command, ['/bin/xdg-open', 'u']);

    final spawn = _Spawned();
    final nul = await launch(
      'a\x00b',
      spawn: spawn.call,
      which: _has(['xdg-open']),
    );
    expect(nul.ok, isFalse);
    expect(spawn.commands, isEmpty);
    expect(log, hasLength(3));
  });

  test('a child knows its exit once the program has ended', () async {
    final child = Child(Future.syncValue(3));
    await pumpEventQueue();
    expect(child.watchable, isTrue);
    expect(child.poll(), 3);
    expect(Child().watchable, isFalse);
  });

  test('the real launcher passes the exit status on', () async {
    final seen = <Object>[];
    final child = await startInOwnSession(
      ['prog', 'arg'],
      start: (program, arguments, {mode = ProcessStartMode.normal}) async {
        seen.addAll([program, ...arguments, mode]);
        return _Ended();
      },
    );
    await pumpEventQueue();
    expect(child.poll(), 7);
    expect(seen.sublist(seen.length - 3), [
      'prog',
      'arg',
      ProcessStartMode.inheritStdio,
    ]);
  });

  test('puts the command in a new session with setsid', () {
    expect(ownSession(['a', 'b'], which: _has(['setsid'])), [
      '/bin/setsid',
      '--wait',
      'a',
      'b',
    ]);
    expect(ownSession(['a'], which: _has([])), ['a']);
  });

  test('the tutor is elsewhere only with drop-in, no flag and no peer', () {
    final home = tempHome();
    final units = '${home.home}/.config/systemd/user';
    final environment = {'XDG_RUNTIME_DIR': '${home.home}/run'};
    bool away() => tutorElsewhere(home, environment: environment);

    expect(away(), isFalse);
    put('$units/tutor.service.d/failover.conf', '');
    expect(away(), isTrue);
    // Without the variable it asks under /run/user/<uid>; only that it can.
    expect(tutorElsewhere(home, environment: {}), isA<bool>());
    put('$units/tutor-peer.service', '');
    expect(away(), isFalse);
    File('$units/tutor-peer.service').deleteSync();
    put('${home.home}/run/failover/active', '');
    expect(away(), isFalse);
  });

  test('finds the tutor on PATH or installed', () {
    final home = tempHome();
    final environment = {'XDG_RUNTIME_DIR': '${home.home}/run'};
    String? find([List<String> names = const []]) =>
        findTutor(home, which: _has(names), environment: environment);

    expect(find(), isNull);
    _installTutor(home, '600');
    expect(find(), isNull);
    _installTutor(home, '700');
    expect(find(), '${home.home}/.local/bin/tutor');
    put('${home.home}/.config/systemd/user/tutor.service.d/failover.conf', '');
    expect(find(), isNull);
    expect(find(['tutor']), '/bin/tutor');
  });

  test('runs the tutor on a route', () async {
    final log = catchLog();
    final home = tempHome();
    final spawn = _Spawned();
    Future<LaunchResult> open(List<String> names) => launchTutor(
      '/learn/a',
      home,
      spawn: spawn.call,
      which: _has(names),
      environment: const {},
    );

    final none = await open([]);
    expect(none.ok, isFalse);
    expect(none.reason, 'no tutor launcher on PATH or in ~/.local/bin');
    expect(log.single, contains('could not open /learn/a'));

    expect((await open(['tutor'])).ok, isTrue);
    expect(spawn.commands.single, ['/bin/tutor', '--route', '/learn/a']);
  });
}
