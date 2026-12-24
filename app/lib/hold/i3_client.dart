/// Talks to i3 through `i3-msg`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/hold/i3_scene.dart';

/// Runs a program to its end; `Process.run` in production.
typedef RunProgram = Future<ProcessResult> Function(
  String program,
  List<String> args,
);

/// Starts a program and leaves it running; `Process.start` in production.
typedef StartProgram = Future<Process> Function(
  String program,
  List<String> args,
);

/// i3 did not answer. The caller counts these: one is a hiccup, many in a row
/// mean the desktop is gone.
class I3Unreachable implements Exception {
  /// With what `i3-msg` said.
  const new(this.reason);

  /// What went wrong.
  final String reason;

  @override
  String toString() => 'i3 did not answer: $reason';
}

/// A thin client: questions, commands and the event stream.
class I3Client {
  /// Uses [run] and [start] for every process.
  new({RunProgram? run, StartProgram? start})
    : _run = run ?? Process.run,
      _start = start ?? Process.start;

  final RunProgram _run;
  final StartProgram _start;
  Process? _events;

  /// Whether the i3 config defines the binding mode [name].
  ///
  /// Asked first, always: `mode "x"` for an unknown mode fails, and without
  /// the mode every i3 shortcut would still leave the screen.
  Future<bool> hasMode(String name) async =>
      (await _ask('get_binding_modes') as List<Object?>? ?? const []).contains(
        name,
      );

  /// Everything the plan needs, read fresh.
  Future<I3Scene> scene() async => I3Scene.parse(
    tree: await _ask('get_tree'),
    workspaces: await _ask('get_workspaces'),
    bindingState: await _ask('get_binding_state'),
  );

  /// Runs [commands] in order, in one call, so nothing gets between them.
  ///
  /// i3's "success" is not believed: the next scene shows what happened.
  Future<void> command(List<String> commands) async {
    if (commands.isEmpty) return;
    await _call([commands.join('; ')]);
  }

  /// One item per window, workspace or mode event and per key of the mode;
  /// true for Ctrl+T. Ends when i3 goes away.
  Future<Stream<bool>> events() async {
    final process = _events = await _start('i3-msg', const [
      '-t',
      'subscribe',
      '-m',
      '["window","workspace","mode","binding"]',
    ]);
    unawaited(process.stderr.drain<void>());
    return process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .map(_isCtrlT);
  }

  /// i3 reports a key of the mode although its command is `nop`.
  static bool _isCtrlT(String line) =>
      line.contains('"binding"') &&
      switch (jsonDecode(line)) {
        {'binding': {'symbol': 't', 'event_state_mask': ['ctrl']}} => true,
        _ => false,
      };

  /// Ends the event stream.
  void close() => _events?.kill();

  Future<Object?> _ask(String type) async {
    final answer = await _call(['-t', type]);
    try {
      return jsonDecode(answer);
    } on FormatException catch (error) {
      throw I3Unreachable('$type: ${error.message}');
    }
  }

  Future<String> _call(List<String> args) async {
    try {
      final result = await _run('i3-msg', args);
      // Exit 2 is "a command failed", which the next look finds by itself.
      if (result.exitCode == 0 || result.exitCode == 2) {
        return '${result.stdout}';
      }
      throw I3Unreachable('${result.stderr}'.trim());
    } on ProcessException catch (error) {
      throw I3Unreachable(error.message);
    }
  }
}
