/// Opens a problem in the real browser, and the tutor on a route
/// (`_browser.py`). It only starts programs and knows nothing about locks.
///
/// Each runs under `systemd-run --user --scope` when that exists: a browser
/// in the lock's own cgroup would die with the lock.
library;

import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';

/// Tried in order; `xdg-open` follows the desktop's own default.
const openers = ['xdg-open', 'x-www-browser', 'firefox'];

/// The tutor's launcher: `tutor --route <route>` opens its own window.
const tutorName = 'tutor';

/// `systemd-run` flags for the opener's own scope.
const scopeFlags = ['--user', '--scope', '--collect', '--quiet'];

/// A started program, asked for its exit status without waiting.
class Child {
  /// A program whose end is [exit]; without it, it is never seen to end.
  new([Future<int>? exit]) : watchable = exit != null {
    unawaited(exit?.then((status) => _status = status));
  }

  /// Whether the end can ever be seen.
  final bool watchable;

  int? _status;

  /// The exit status, or null while it runs.
  int? poll() => _status;
}

/// Starts a command in a session of its own and does not wait for it.
typedef Launcher = Future<Child> Function(List<String> command);

/// What came of trying to open something.
class LaunchResult {
  /// An attempt; [child] is there when something was started.
  const new({
    required this.ok,
    required this.reason,
    this.command = const [],
    this.child,
  });

  /// Whether a program was started.
  final bool ok;

  /// Why, in words that can be shown.
  final String reason;

  /// The command tried.
  final List<String> command;

  /// The started program, to watch its exit.
  final Child? child;
}

/// [command] behind `setsid --wait`, which gives it a new session and still
/// passes its exit status on. `dart:io` cannot do both by itself.
List<String> ownSession(List<String> command, {Which which = findProgram}) {
  final setsid = which('setsid');
  return setsid == null ? command : [setsid, '--wait', ...command];
}

/// What `Process.start` is, so a test can stand in for it.
typedef ProcessStarter = Future<Process> Function(
  String program,
  List<String> arguments, {
  ProcessStartMode mode,
});

/// The real [Launcher]; the program shares this one's output.
Future<Child> startInOwnSession(
  List<String> command, {
  ProcessStarter start = Process.start,
}) async {
  final full = ownSession(command);
  final process = await start(
    full.first,
    full.sublist(1),
    mode: ProcessStartMode.inheritStdio,
  );
  return Child(process.exitCode);
}

/// The first opener there is, or null.
///
/// Asked before the lock gives up its grab for a browser.
String? findOpener({Which which = findProgram}) {
  for (final name in openers) {
    if (which(name) case final found?) return found;
  }
  return null;
}

/// Opens [url] in a detached browser. Never throws.
Future<LaunchResult> launch(
  String url, {
  Launcher spawn = startInOwnSession,
  Which which = findProgram,
}) async {
  final opener = findOpener(which: which);
  if (opener == null) {
    final reason = 'no browser launcher found (tried ${openers.join(', ')})';
    guardLog('could not open $url: $reason');
    return LaunchResult(ok: false, reason: reason);
  }
  return await _run([..._scope(which), opener, url], opener, url, spawn);
}

/// Whether the tutor belongs to the other PC now, so it cannot open here.
///
/// One of two PCs runs it: with the failover drop-in it runs only while the
/// `active` file exists, and `tutor-peer.service` opens the other PC's tutor.
/// Only looks at files, as every poll with due cards asks.
bool tutorElsewhere(GuardFiles files, {Map<String, String>? environment}) {
  final units = '${files.home}/.config/systemd/user';
  final set = (environment ?? Platform.environment)['XDG_RUNTIME_DIR'];
  final runtime = set == null || set.isEmpty ? '/run/user/${_userId()}' : set;
  bool there(String path) =>
      FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;
  return File('$units/tutor.service.d/failover.conf').existsSync() &&
      !there('$runtime/failover/active') &&
      !there('$units/tutor-peer.service');
}

/// The tutor launcher's path, or null; starts nothing.
///
/// The installed one does not count while only the other PC has the tutor:
/// it would wait 20 s and fail. A check's fake on `PATH` still does.
String? findTutor(
  GuardFiles files, {
  Which which = findProgram,
  Map<String, String>? environment,
}) {
  final installed = '${files.home}/.local/bin/$tutorName';
  var found = which(tutorName);
  if (found == null) {
    final stat = File(installed).statSync();
    if (stat.type == FileSystemEntityType.file && stat.mode & 0x49 != 0) {
      found = installed;
    }
  }
  if (found == installed && tutorElsewhere(files, environment: environment)) {
    return null;
  }
  return found;
}

/// Runs `tutor --route <route>` detached and scoped. Never throws.
Future<LaunchResult> launchTutor(
  String route,
  GuardFiles files, {
  Launcher spawn = startInOwnSession,
  Which which = findProgram,
  Map<String, String>? environment,
}) async {
  final tutor = findTutor(files, which: which, environment: environment);
  if (tutor == null) {
    const reason = 'no $tutorName launcher on PATH or in ~/.local/bin';
    guardLog('could not open $route: $reason');
    return const LaunchResult(ok: false, reason: reason);
  }
  final command = [..._scope(which), tutor, '--route', route];
  return await _run(command, tutor, route, spawn);
}

List<String> _scope(Which which) {
  final runner = which('systemd-run');
  return runner == null ? const [] : [runner, ...scopeFlags];
}

/// The real user id; the second word of the `Uid:` line.
String _userId() =>
    File('/proc/self/status')
        .readAsLinesSync()
        .firstWhere((line) => line.startsWith('Uid:'))
        .split(RegExp(r'\s+'))[1];

Future<LaunchResult> _run(
  List<String> command,
  String opener,
  String what,
  Launcher spawn,
) async {
  try {
    // A slug comes from LeetCode unchecked, and a NUL would cut it short.
    if (command.any((word) => word.contains('\x00'))) {
      throw const FormatException('embedded null byte');
    }
    final child = await spawn(command);
    guardLog('opened $what with $opener');
    return LaunchResult(
      ok: true,
      reason: 'opened with $opener',
      command: command,
      child: child,
    );
  } on Object catch (error, trace) {
    guardLog('could not open $what: $error\n$trace');
    return LaunchResult(
      ok: false,
      reason: '$opener could not be started: $error',
      command: command,
    );
  }
}
