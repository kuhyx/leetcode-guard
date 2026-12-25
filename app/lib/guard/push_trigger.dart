/// Asks for a snapshot push when the production ledger changes
/// (`_push_trigger.py`).
///
/// The push runs in its own process, so the gate never waits for the network.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// Starts a command and does not wait for it to end.
typedef Spawn = Future<void> Function(List<String> command);

/// Where the program [name] is, or null.
typedef Which = String? Function(String name);

/// The first file called [name] that can be run in the folders of `PATH`.
String? findProgram(String name, [Map<String, String>? environment]) {
  final path = (environment ?? Platform.environment)['PATH'] ?? '';
  for (final folder in path.split(':')) {
    if (folder.isEmpty) continue;
    final stat = File('$folder/$name').statSync();
    if (stat.type == FileSystemEntityType.file && stat.mode & 0x49 != 0) {
      return '$folder/$name';
    }
  }
  return null;
}

/// The command that runs one push of [program], detached.
///
/// Through `systemd-run` when there is one: a plain child is killed with the
/// cgroup of a oneshot unit as soon as that unit ends.
List<String> pushCommand({List<String>? program, Which which = findProgram}) {
  final inner = [
    ...program ?? [Platform.resolvedExecutable],
    '--push-snapshot',
  ];
  final runner = which('systemd-run');
  if (runner == null) return inner;
  return [runner, '--user', '--no-block', '--collect', '--quiet', ...inner];
}

/// Starts [command] in its own session, with no input or output.
Future<void> spawnDetached(List<String> command) async {
  await Process.start(
    command.first,
    command.sublist(1),
    mode: ProcessStartMode.detached,
  );
}

/// Requests a push if [path] is the production ledger of [files]. Never
/// throws.
///
/// Demo and test ledgers never publish.
Future<bool> requestPush(
  String path,
  GuardFiles files, {
  Spawn spawn = spawnDetached,
  List<String>? command,
}) async {
  if (path != files.ledger) return false;
  try {
    await spawn(command ?? pushCommand());
  } on ProcessException catch (error) {
    guardLog('could not request a snapshot push: $error');
    return false;
  }
  return true;
}
