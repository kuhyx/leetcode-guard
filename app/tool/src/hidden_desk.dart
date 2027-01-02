/// A hidden desktop with a real i3, for the checks of the exercise screen.
///
/// Xvfb with an access cookie, like the real desktop, a stand-in page, and a
/// stand-in Claude that tries to break out. Never the live display.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// The `app` folder of this checkout.
final String app = File.fromUri(Platform.script).parent.parent.path;

/// The program under test.
final String holdProgram = '$app/build/hold/bundle/bin/exercise_hold';

/// The page that the hold is asked for.
const url = 'https://leetcode.com/problems/two-sum/';

/// One check: what must be true, and whether it is.
typedef Check = (String name, bool passed);

/// Where a window is: its workspace, and whether it is in fullscreen.
typedef Place = (String workspace, bool full);

/// A node of the i3 tree.
typedef Node = Map<String, dynamic>;

/// Waits [milliseconds].
Future<void> pause(int milliseconds) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

/// The checks that need one desktop after the other.
typedef Part = Future<List<Check>> Function(Desk desk);

/// Runs the [parts] side by side, each on a hidden desktop of its own, prints
/// every check and exits: 1 if any failed.
Future<Never> runChecks(List<Part> parts, {bool standInSearch = true}) async {
  if (!File(holdProgram).existsSync()) {
    stdout.writeln(
      'FAIL no $holdProgram: in app/, '
      'dart build cli -t bin/exercise_hold.dart -o build/hold',
    );
    exit(1);
  }
  final seen = await Future.wait([
    for (final (nth, part) in parts.indexed)
      _onDesk(part, nth, standInSearch: standInSearch),
  ]);
  var failed = false;
  for (final (name, passed) in seen.expand((checks) => checks)) {
    failed |= !passed;
    stdout.writeln('${passed ? 'ok  ' : 'FAIL'} $name');
  }
  exit(failed ? 1 : 0);
}

/// What [part] sees on the [nth] desktop of this run.
Future<List<Check>> _onDesk(
  Part part,
  int nth, {
  required bool standInSearch,
}) async {
  final scratch = Directory.systemTemp.createTempSync('hidden-desk');
  final desk = Desk._(scratch.path, nth, standInSearch: standInSearch);
  try {
    await desk._open();
    return await part(desk);
  } finally {
    await desk._close();
    scratch.deleteSync(recursive: true);
  }
}

/// The hidden desktop and what runs on it.
final class Desk {
  new _(this.scratch, int nth, {required bool standInSearch})
    : _display = ':${500 + pid % 400 + 400 * nth}',
      // Under the runtime folder, where the real i3 keeps its socket too.
      _socket = '${Platform.environment['XDG_RUNTIME_DIR']}/hold-$pid-$nth' {
    env = {
      ...Platform.environment,
      'DISPLAY': _display,
      'XAUTHORITY': '$scratch/cookie',
      'I3SOCK': _socket,
      'EXERCISE_BROWSER': '$scratch/browser',
      'EXERCISE_CLAUDE': '$scratch/claude',
      if (standInSearch) 'EXERCISE_SEARCH': '$scratch/search',
      'XDG_STATE_HOME': '$scratch/state',
    };
  }

  /// A folder that is gone after the checks.
  final String scratch;

  /// What each program on the desktop gets.
  late final Map<String, String> env;

  final String _display;
  final String _socket;
  final List<Process> _running = [];

  /// Writes the stand-ins and starts X and i3.
  Future<void> _open() async {
    final random = Random.secure();
    final cookie = [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    _must(['xauth', 'add', _display, '.', cookie]);
    script(
      'browser',
      'exec xterm -title "1. Two Sum - LeetCode - Helium" -e sleep 600',
    );
    script('claude', '''
export DISPLAY=$_display I3SOCK=$_socket
{
  i3-msg 'mode "default"' && echo "OUT: i3"
  i3-msg -s /run/user/\$UID/i3/* 'nop' && echo "OUT: live i3"
  xdotool getmouselocation && echo "OUT: display"
  systemctl --user list-units && echo "OUT: systemd"
  pgrep exercise_hold && echo "OUT: processes"
  echo "asked: \${@: -1}"
} >$scratch/out 2>/dev/null
exec sleep 600''');
    script(
      'search',
      'exec xterm -class leetcode-search -title Search -e sleep 600',
    );
    File('$scratch/conf').writeAsStringSync('''
font pango:monospace 8
ipc-socket $_socket
bindsym Mod4+2 workspace 2
bindsym Mod4+Shift+q kill
include $app/tool/i3-exercise.conf
''');
    await start([
      ...['Xvfb', _display, '-auth', '$scratch/cookie'],
      ...['-screen', '0', '1600x1200x24'],
    ]);
    await _answers(['xdotool', 'getmouselocation']);
    await start(['i3', '-c', '$scratch/conf']);
    await _answers(['i3-msg', '-t', 'get_version']);
  }

  /// Writes the program [name] into [scratch] and gives its path.
  String script(String name, String body) {
    final path = '$scratch/$name';
    File(path).writeAsStringSync('#!/bin/bash\n$body\n');
    _must(['chmod', '755', path]);
    return path;
  }

  ProcessResult _run(List<String> command) => Process.runSync(
    command.first,
    command.sublist(1),
    environment: env,
    includeParentEnvironment: false,
    stdoutEncoding: utf8,
  );

  ProcessResult _must(List<String> command) {
    final done = _run(command);
    if (done.exitCode != 0) {
      throw StateError('${command.join(' ')}: ${done.stderr}');
    }
    return done;
  }

  /// Waits for X or i3 to be up: on a busy PC that takes longer than 1 s.
  Future<void> _answers(List<String> question) async {
    final watch = Stopwatch()..start();
    while (_run(question).exitCode != 0) {
      if (watch.elapsed > const Duration(seconds: 20)) {
        throw StateError('the hidden desktop did not start: ${question.first}');
      }
      await pause(100);
    }
  }

  /// Runs [command] to its end on the desktop and gives its exit code.
  int run(List<String> command) => _run(command).exitCode;

  /// Starts [command] on the desktop. Its stdin stays open.
  Future<Process> start(List<String> command) async {
    final process = await Process.start(
      command.first,
      command.sublist(1),
      environment: env,
      includeParentEnvironment: false,
    );
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    _running.add(process);
    return process;
  }

  /// Starts the program under test with [args].
  Future<Process> hold(List<String> args) => start([holdProgram, ...args]);

  /// Asks or tells i3 something.
  dynamic i3(List<String> args) =>
      jsonDecode(_run(['i3-msg', ...args]).stdout as String);

  /// Presses [keys].
  Future<void> keys(List<String> keys) async {
    _must(['xdotool', 'key', ...keys]);
    await pause(400);
  }

  /// Types [text].
  void type(String text) => _must(['xdotool', 'type', '--delay', '5', text]);

  /// Every window, with its workspace and whether it is in fullscreen.
  Iterable<(Node, Place)> tree() sync* {
    Iterable<(Node, Place)> walk(Node node, String space, bool full) sync* {
      var (here, covers) = (space, full);
      if (node['type'] == 'workspace') {
        here = node['name'] as String;
      } else if (space != '' && node['fullscreen_mode'] != 0) {
        covers = true;
      }
      if (node['window'] != null) yield (node, (here, covers));
      for (final list in ['nodes', 'floating_nodes']) {
        for (final child in node[list] as List<dynamic>) {
          yield* walk(child as Node, here, covers);
        }
      }
    }

    yield* walk(i3(['-t', 'get_tree']) as Node, '', false);
  }

  /// The first word of each title, and where that window is.
  Map<String, Place> windows() => {
    for (final (node, place) in tree()) word(node): place,
  };

  /// The first word of the title of [node].
  static String word(Node node) => '${node['name']}'.split(' ').first;

  /// The mode that the shortcuts of i3 are in.
  String mode() => (i3(['-t', 'get_binding_state']) as Node)['name'] as String;

  /// Whether the page and Claude cover the screen and the shortcuts are off.
  bool held() {
    final seen = windows();
    return mode() == 'exercise' &&
        seen['1.'] == ('exercise', true) &&
        seen['Claude'] == ('exercise', true);
  }

  /// Whether the screen is held within [seconds].
  Future<bool> waitHeld([int seconds = 12]) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < Duration(seconds: seconds)) {
      if (held()) return true;
      await pause(200);
    }
    stdout.writeln('  not held: ${mode()} ${windows()}');
    return false;
  }

  Future<void> _close() async {
    for (final process in _running.skip(1).toList().reversed) {
      process.kill(ProcessSignal.sigkill);
      await process.exitCode;
    }
    if (_running.firstOrNull case final x?) {
      x.kill(); // ended by force, X would leave its lock file
      await x.exitCode;
    }
    final socket = File(_socket);
    if (FileSystemEntity.typeSync(_socket) != FileSystemEntityType.notFound) {
      socket.deleteSync();
    }
  }
}

/// Whether [process] ends within 5 s, and with 0.
Future<bool> endsWell(Process process) async {
  final code = await process.exitCode.timeout(
    const Duration(seconds: 5),
    onTimeout: () => -1,
  );
  return code == 0;
}
