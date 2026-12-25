/// Holds the exercise on the screen while study mode is on (`_hold.py`).
///
/// The program `exercise_hold` puts LeetCode or the tutor in fullscreen with
/// i3's shortcuts off. The pipe to its stdin is the safety line: the hold ends
/// when the pipe closes, so a lock that dies gives the PC back.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/launch_watch.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';

/// How long the program and i3 get to answer: a hung i3 costs this much once
/// per press, and then the page opens without the hold.
const holdAnswer = Duration(seconds: 2);

/// What `Process.start` is, with the environment a hold needs.
typedef HoldStarter = Future<Process> Function(
  String program,
  List<String> arguments, {
  Map<String, String>? environment,
  bool includeParentEnvironment,
});

void _afterTimer(Duration delay, void Function() body) => Timer(delay, body);

/// Starts and stops the one `exercise_hold` of this lock.
class ExerciseHold implements ScreenHold {
  /// The program built at [program]; nothing runs until [start].
  new(
    this.program, {
    this._starter = Process.start,
    this._after = _afterTimer,
    this._environment,
  });

  /// The path of `exercise_hold`.
  final String program;

  final HoldStarter _starter;
  final After _after;
  final Map<String, String>? _environment;

  bool _broken = false;
  bool _withPage = false;
  int _turn = 0;
  Process? _process;
  Child? _child;

  @override
  TutorTask? task;

  @override
  Child? get process => _child;

  @override
  bool get active => _child != null && _child!.poll() == null;

  @override
  bool get hasTab => _withPage && active;

  @override
  void turnTab() {
    // A hold that just ended reports the broken pipe on `stdin.done`.
    _process?.stdin.write('tab\n'); // `kTurnTab`, `hold_main.dart`
  }

  @override
  Future<bool> ready() async {
    if (_broken || !File(program).existsSync()) return false;
    return await _answer(program, ['--check']) == 0;
  }

  @override
  Future<Child?> start(String url) => _start(['--url', url], page: true);

  @override
  Future<Child?> startTutor(String route, TutorTask? task) async {
    final child = await _start(['--tutor', route], page: false);
    if (child != null) this.task = task;
    return child;
  }

  Future<Child?> _start(List<String> what, {required bool page}) async {
    stop();
    _withPage = page;
    final turn = _turn;
    final Process process;
    try {
      process = await _spawn(program, what);
    } on Object catch (error, trace) {
      guardLog('could not start the exercise screen: $error\n$trace');
      _broken = true;
      return null;
    }
    unawaited(process.stdin.done.then<void>((_) {}, onError: _pipeBroke));
    _logLines(process.stdout);
    _logLines(process.stderr);
    if (turn != _turn) {
      // Stopped while it was starting.
      _release(process);
      return null;
    }
    _process = process;
    return _child = Child(process.exitCode);
  }

  @override
  void stop() {
    _turn++;
    final process = _process;
    _process = null;
    _child = null;
    task = null;
    if (process != null) _release(process);
  }

  @override
  Future<void> giveUp() async {
    _broken = true;
    stop();
    // A hold that ends by itself has done this; a killed one has not.
    await _answer('i3-msg', ['mode "default"']);
  }

  static void _release(Process process) {
    unawaited(process.stdin.close().then<void>((_) {}, onError: _pipeBroke));
    process.kill();
  }

  static void _pipeBroke(Object error) =>
      guardLog('the exercise screen took no more input: $error');

  static void _logLines(Stream<List<int>> output) {
    output
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) => guardLog('exercise screen: $line'));
  }

  Future<Process> _spawn(String command, List<String> arguments) {
    // Without `I3SOCK`, `i3-msg` asks the i3 of `DISPLAY`: a lock on a hidden
    // display would otherwise hold the real desktop.
    final environment = {..._environment ?? Platform.environment}
      ..remove('I3SOCK');
    return _starter(
      command,
      arguments,
      environment: environment,
      includeParentEnvironment: false,
    );
  }

  /// The exit status, or null when there was no answer.
  Future<int?> _answer(String command, List<String> arguments) async {
    final Process process;
    try {
      process = await _spawn(command, arguments);
    } on Object catch (error) {
      guardLog('no answer from $command: $error');
      return null;
    }
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    final answer = Completer<int?>();
    unawaited(
      process.exitCode.then((status) {
        if (!answer.isCompleted) answer.complete(status);
      }),
    );
    _after(holdAnswer, () {
      if (answer.isCompleted) return;
      guardLog('no answer from $command in ${holdAnswer.inSeconds} s');
      process.kill(ProcessSignal.sigkill);
      answer.complete(null);
    });
    return await answer.future;
  }
}
