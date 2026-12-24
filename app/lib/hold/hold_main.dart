/// The `exercise_hold` program: reads its arguments, wires the parts.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/hold/exercise_hold.dart';
import 'package:leetcode_guard/hold/hold_commands.dart';
import 'package:leetcode_guard/hold/hold_plan.dart';
import 'package:leetcode_guard/hold/hold_slot.dart';
import 'package:leetcode_guard/hold/i3_client.dart';
import 'package:leetcode_guard/hold/search_tab.dart';

/// Exit code for arguments that make no sense.
const kUsage = 64;

/// The line on [holdMain]'s input that turns to the other tab (`_hold.py`).
const kTurnTab = 'tab';

/// Runs `--check` (0 when i3 is set up for the hold), `--url <address>` (the
/// page and Claude) or `--tutor <route>`.
///
/// The hold ends when [input] ends or [signals] fires. The lock keeps the
/// other end of [input] open, so a lock that dies, however it dies, gives the
/// PC back. A line [kTurnTab] on it does what Ctrl+T does.
Future<int> holdMain(
  List<String> args, {
  required Map<String, String> env,
  required Stream<List<int>> input,
  required Stream<void> signals,
  required void Function(String line) log,
  I3Client? i3,
  StartProgram start = Process.start,
}) async {
  final client = i3 ?? I3Client();
  try {
    switch (args) {
      case ['--check']:
        return (await client.hasMode(kHoldMode)
                ? HoldEnd.stopped
                : HoldEnd.noMode)
            .code;
      case ['--url' || '--tutor', final target]:
        final stop = Completer<void>();
        void end([Object? _]) => stop.isCompleted ? null : stop.complete();
        final hold = args.first == '--tutor'
            ? ExerciseHold.tutor(
                i3: client,
                tutor: _launcher(tutorCommand(target, env), start, log),
                log: log,
                adopt: target == kTutorHome,
              )
            : ExerciseHold(
                i3: client,
                page: _launcher(pageCommand(target, env), start, log),
                coach: _launcher(coachCommand(target, env), start, log),
                extra: _searchLauncher(env, start, log),
                log: log,
              );
        final watching = [
          utf8.decoder
              .bind(input)
              .transform(const LineSplitter())
              .listen(
                (line) => line == kTurnTab ? hold.turnTab() : null,
                onDone: end,
                onError: end,
              ),
          signals.listen(end),
        ];
        final result = await hold.run(stop.future);
        for (final subscription in watching) {
          await subscription.cancel();
        }
        log('the exercise screen ended: ${result.name}');
        return result.code;
      default:
        log('usage: exercise_hold --check | --url <address> | --tutor <route>');
        return kUsage;
    }
  } on I3Unreachable catch (error) {
    log('$error');
    return HoldEnd.noDesktop.code;
  }
}

/// The extra tab. Without its files there is no tab, never a free browser.
Launch _searchLauncher(
  Map<String, String> env,
  StartProgram start,
  void Function(String line) log,
) => () async {
  try {
    writeSearchFiles(env);
  } on FileSystemException catch (error) {
    log('no extra tab: $error');
    return () {};
  }
  return await _launcher(searchCommand(env), start, log)();
};

/// A program that does not start is logged and counts as a window that never
/// came; the hold decides what that means.
Launch _launcher(
  List<String> command,
  StartProgram start,
  void Function(String line) log,
) => () async {
  try {
    final process = await start(command.first, command.sublist(1));
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    return process.kill;
  } on ProcessException catch (error) {
    log('could not start ${command.first}: ${error.message}');
    return () {};
  }
};
