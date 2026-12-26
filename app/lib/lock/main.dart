/// `leetcode_guard_lock`: the lock's window.
///
/// Only wiring. `bin/leetcode_guard.dart` runs first: it waits for the X
/// server, without which GTK ends this program before any Dart runs, and
/// becomes this program, with the same arguments, only for a run that may
/// want a window. The rules then decide again from the start.
///
/// Build: `scripts/build_dart.sh`; `scripts/verify_dart_lock.sh` runs it on
/// a hidden screen.
// Nothing here can run without a real X server.
// coverage:ignore-file
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:leetcode_guard/guard/cli_args.dart';
import 'package:leetcode_guard/guard/error_report.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_preview.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/program_end.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/screen_hold.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/shipped.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/study_restart.dart';
import 'package:leetcode_guard/guard/sync.dart';
import 'package:leetcode_guard/hold/i3_client.dart';
import 'package:leetcode_guard/lock/lock_app.dart';
import 'package:leetcode_guard/lock/lock_start.dart';
import 'package:leetcode_guard/lock/stall_watch.dart';
import 'package:leetcode_guard/lock/x_screen.dart';

/// The exit code after a signal that came before the window: not 0, which
/// tells the evening that the day is paid.
const _stopped = 143;

LockStart? _start;

void main(List<String> args) {
  final errors = ErrorReporter();
  // One failure must not end the lock: it goes on with a mark on its window.
  void failed(Object error, StackTrace? stack) {
    if (readerGone(error)) return;
    errors.uncaught(error, stack ?? StackTrace.empty);
    _start?.window?.warn(Glyph.blind);
  }

  final run = runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (details) =>
        failed(details.exception, details.stack);
    PlatformDispatcher.instance.onError = (error, stack) {
      failed(error, stack);
      return true;
    };
    var code = 1;
    try {
      code = await _run(parseCliArgs(args), errors);
    } on CliExit catch (end) {
      stdout.write(end.out);
      stderr.write(end.err);
      code = end.code;
    } on Object catch (error, stack) {
      // The run itself broke. Staying would be a program without a window;
      // systemd starts it again.
      errors.uncaught(error, stack);
    }
    await endProgram(code, failed: errors.uncaught);
  }, failed);
  unawaited(run);
}

Future<int> _run(CliArgs args, ErrorReporter errors) {
  final files = GuardFiles.real();
  final shipped = Shipped.around(Platform.resolvedExecutable);
  final key = HmacKey.read();
  final marker = StudyMarker();
  final i3 = I3Client(run: _runForI3);
  final network = LedgerSync(files, http.Client());
  Future<void> sync(String path) => network.syncQuietly(path, key);

  final start = _start = LockStart(
    screen: GtkXScreen.new,
    files: files,
    curriculum: shipped.curriculum,
    keyFile: defaultKeyPath,
    sync: sync,
    push: (path) =>
        requestPush(path, files, command: pushCommand(program: [shipped.cli])),
    scene: i3.scene,
    stop: _signals(),
    onWindow: (window) {
      watchStalls(errors);
      runApp(LockApp(window: window));
    },
    marker: marker,
  );
  final parts = RunParts(
    files: files,
    paths: shipped.paths(files),
    key: key,
    ask: () => openLeetCode(files),
    // GTK is up, so X is there.
    waitForX: (_) async => true,
    sync: sync,
    wasStudying: marker.read,
    showLock: start.show,
    hold: ExerciseHold(shipped.hold),
    display: Platform.environment['DISPLAY'],
  );
  if (args.has('--tomorrow')) return cmdTomorrow(parts);
  return cmdLock(parts, switch (args) {
    _ when args.has('--evening') => .evening,
    _ when args.has('--production') => .production,
    _ => .demo,
  });
}

/// SIGTERM and SIGINT. Before there is a window nothing has to be given back,
/// and a run that waits for the morning must not outlive its stop.
Stream<void> _signals() {
  final stop = StreamController<void>.broadcast();
  for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
    signal.watch().listen((_) {
      guardLog('$signal');
      if (_start?.window == null) exit(_stopped);
      stop.add(null);
    });
  }
  return stop.stream;
}

/// Runs i3-msg without `I3SOCK`: after an i3 restart it names a dead socket.
Future<ProcessResult> _runForI3(String program, List<String> args) =>
    Process.run(
      program,
      args,
      environment: {...Platform.environment}..remove('I3SOCK'),
      includeParentEnvironment: false,
    );
