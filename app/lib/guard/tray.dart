/// The tray icon: the state as an icon, the summary at the pointer, and a
/// click that opens the status app.
///
/// It asks the installed guard, not this copy: the icon lives for days, and a
/// deploy must not leave it with old rules.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:tray_icon/tray_icon.dart';

/// The name of the app; the rest of what the tray says is glyphs.
const trayName = 'LeetGuard';

/// What the tray says when the guard gives no summary.
const unavailable = '⚠';

const _menu = [TrayItem('refresh', '⟳'), TrayItem('quit', '✕')];

/// Speech bubbles, not the shields of other trays: at 24 px only the outline
/// tells two icons apart. All three come from one icon theme.
const _icons = {
  'ok': 'user-available',
  'warn': 'user-away',
  'lock': 'user-busy',
};

/// What the tray does when it runs a program: its words, or a throw.
typedef Ask = Future<String> Function(List<String> command);

/// Starts a program that lives on after the tray.
typedef Launch = Future<void> Function(List<String> command);

/// The rules of the tray, with no screen.
final class Tray {
  /// A tray for the home folder [home].
  new(this.home, {this.ask = askProgram, this.launch = launchProgram});

  /// The home folder of the user.
  final String home;

  /// Runs a program and gives what it says.
  final Ask ask;

  /// Starts the status app.
  final Launch launch;

  /// What opens the status app.
  String get launcher =>
      '$home/src/leetcode-guard/app/tool/leetcode_guard_app.sh';

  Future<String> _status(String option) async {
    try {
      return await ask([
        '$home/.local/lib/leetcode-guard/current/bin/leetcode-guard',
        'status-cli',
        option,
      ]);
    } on Object catch (error) {
      guardLog('the status command failed: $error');
      return '';
    }
  }

  Future<String> _summary() async {
    final said = await _status('--summary');
    return said.isEmpty ? unavailable : said;
  }

  /// What the tray shows now.
  Future<TrayLook> look() async {
    final state = await _status('--state');
    return TrayLook(
      icon: _icons[state] ?? _icons['warn']!,
      tooltip: await _summary(),
      menu: _menu,
    );
  }

  /// A left click: the status app, or else the summary as a notification.
  Future<void> open() async {
    try {
      if (File(launcher).existsSync()) {
        return await launch(['/bin/bash', launcher]);
      }
      guardLog('the launcher $launcher is missing: showing the summary');
    } on Object catch (error) {
      guardLog('could not start the status app $launcher: $error');
    }
    final summary = await _summary();
    try {
      await ask([
        '/usr/bin/notify-send',
        '--app-name=leetcode-guard',
        trayName,
        summary,
      ]);
    } on Object catch (error) {
      guardLog('could not show the notification: $error');
    }
  }
}

/// Runs [command] for 10 seconds at most.
Future<String> askProgram(List<String> command) async {
  final done = await Process.run('/usr/bin/timeout', ['10', ...command]);
  if (done.exitCode == 124 || done.exitCode > 125) {
    throw ProcessException(
      command.first,
      command.sublist(1),
      '${done.stderr}',
      done.exitCode,
    );
  }
  return (done.stdout as String).trim();
}

/// Starts [command] in a session of its own.
Future<void> launchProgram(List<String> command) => Process.start(
  command.first,
  command.sublist(1),
  mode: ProcessStartMode.detached,
);
