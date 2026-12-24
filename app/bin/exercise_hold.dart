/// `exercise_hold`: the exercise screen, held until the lock says stop.
///
/// Only wiring: see `lib/hold/hold_main.dart`. Needs the `exercise` mode in
/// the i3 config (`tool/i3-exercise.conf`); without it `--check` exits 3 and
/// the lock opens the page the old way.
///
/// Build: `dart build cli -t bin/exercise_hold.dart -o build/hold`.
library;

import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/hold/hold_main.dart';

Future<void> main(List<String> args) async {
  final signals = StreamController<void>();
  for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
    signal.watch().listen((_) => signals.add(null));
  }
  exit(
    await holdMain(
      args,
      env: Platform.environment,
      input: stdin,
      signals: signals.stream,
      log: stderr.writeln,
    ),
  );
}
