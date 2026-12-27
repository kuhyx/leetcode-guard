import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/hold/hold_plan.dart';
import 'package:leetcode_guard/hold/i3_client.dart';
import 'package:leetcode_guard/hold/i3_scene.dart';

/// A window for the plan tests; by default the page, alone and in fullscreen.
I3Window window({
  int id = 1,
  String title = 'Two Sum - LeetCode - Helium',
  String wmClass = 'Helium',
  String role = 'browser',
  String workspace = kHoldWorkspace,
  int parent = 10,
  bool parentIsWorkspace = true,
  bool focused = false,
  int? covered,
}) => I3Window(
  id: id,
  title: title,
  wmClass: wmClass,
  role: role,
  workspace: workspace,
  parent: parent,
  parentIsWorkspace: parentIsWorkspace,
  focused: focused,
  covered: covered,
);

/// A process that only knows how to be ended.
class FakeProcess extends Fake implements Process {
  final _out = StreamController<List<int>>();
  bool killed = false;

  /// Writes one line to its output.
  void say(String line) => _out.add(utf8.encode('$line\n'));

  @override
  Stream<List<int>> get stdout => _out.stream;

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => killed = true;
}

/// One window of [FakeI3].
class Desktop {
  new(this.id, this.title, this.wmClass, this.workspace);

  final int id;
  String title;
  final String wmClass;
  String workspace;

  /// Null: directly on the workspace. Else the container around both windows.
  int? group;
}

/// i3 as `i3-msg` shows it: the commands of the hold change it, and it answers
/// the three questions. Behaves as i3 4.25.1 did (DOCS-unclosable-screen.md).
class FakeI3 {
  final windows = <Desktop>[];
  final commands = <String>[];
  final events = FakeProcess();
  final full = <int>{};
  List<String> modes = ['default', kHoldMode];
  String mode = 'default';
  String workspace = '1';
  int? focused;
  bool down = false;
  int _next = 1;

  I3Client get client => I3Client(run: run, start: (_, _) async => events);

  /// A new window on the workspace in front; it takes the keyboard.
  Desktop open(String title, String wmClass) {
    final window = Desktop(_next++, title, wmClass, workspace);
    windows.add(window);
    focused = window.id;
    return window;
  }

  void close(Desktop window) {
    windows.remove(window);
    full.remove(window.id);
    if (focused != window.id) return;
    focused = windows
        .where((other) => other.workspace == window.workspace)
        .firstOrNull
        ?.id;
  }

  /// Whether page and coach share the fullscreen and the shortcuts are off.
  bool get held =>
      mode == kHoldMode &&
      workspace == kHoldWorkspace &&
      full.contains(_kGroup) &&
      windows.where((window) => window.group == _kGroup).length == 2;

  static const _kGroup = 900;

  Future<ProcessResult> run(String program, List<String> args) async {
    if (down) return ProcessResult(0, 1, '', 'no socket');
    final answer = switch (args) {
      ['-t', 'get_binding_modes'] => jsonEncode(modes),
      ['-t', 'get_binding_state'] => jsonEncode({'name': mode}),
      ['-t', 'get_workspaces'] => jsonEncode([
        for (final name in _workspaces)
          {'name': name, 'focused': name == workspace},
      ]),
      ['-t', 'get_tree'] => jsonEncode(_tree()),
      _ => _apply(args.single),
    };
    return ProcessResult(0, 0, answer, '');
  }

  String _apply(String line) {
    for (final command in line.split('; ')) {
      commands.add(command);
      final target = RegExp(r'^\[con_id=(\d+)\] (.*)$').firstMatch(command);
      if (target == null) {
        if (command.startsWith('mode')) mode = command.split('"')[1];
        if (command.startsWith('workspace')) {
          workspace = command.split(' ').last;
        }
        if (command.startsWith('rename workspace')) {
          final [_, from, _, to, _] = command.split('"');
          for (final window in windows) {
            if (window.workspace == from) window.workspace = to;
          }
          if (workspace == from) workspace = to;
        }
        if (command.startsWith('split')) {
          for (final window in windows) {
            if (window.workspace == workspace) window.group = _kGroup;
          }
        }
        continue;
      }
      final id = int.parse(target[1]!);
      final window = windows.where((window) => window.id == id).firstOrNull;
      switch (target[2]!) {
        case final swap when swap.startsWith('swap container with con_id'):
          final other = windows.firstWhere(
            (other) => other.id == int.parse(swap.split(' ').last),
          );
          final place = (window!.workspace, window.group);
          window
            ..workspace = other.workspace
            ..group = other.group;
          other
            ..workspace = place.$1
            ..group = place.$2;
          final (at, to) = (windows.indexOf(window), windows.indexOf(other));
          windows[at] = other;
          windows[to] = window;
        case final move when move.startsWith('move container to workspace'):
          // It says "success" either way.
          if (_shut(move.split(' ').last)) continue;
          window!
            ..workspace = move.split(' ').last
            ..group = null;
        case 'move container to mark _exercise_page':
          window!.group = windows
              .firstWhere((other) => other.wmClass != window.wmClass)
              .group;
        case 'fullscreen enable':
          full
            ..clear()
            ..add(id);
        case 'fullscreen disable':
          full.remove(id);
        case 'focus':
          focused = id;
      }
    }
    return '[{"success":true}]';
  }

  /// i3 lets nothing into [name] while a fullscreen there has the keyboard.
  bool _shut(String name) => windows.any(
    (window) =>
        window.id == focused &&
        window.workspace == name &&
        (full.contains(window.id) ||
            (window.group != null && full.contains(window.group))),
  );

  /// The one in front, and every other one with a window.
  Set<String> get _workspaces => {
    workspace,
    for (final window in windows) window.workspace,
  };

  Map<String, Object?> _tree() {
    Map<String, Object?> node(Desktop window) => {
      'id': window.id,
      'type': 'con',
      'name': window.title,
      'window': window.id,
      'window_properties': {'class': window.wmClass},
      'focused': window.id == focused,
      'fullscreen_mode': full.contains(window.id) ? 1 : 0,
    };
    return {
      'id': 1000,
      'type': 'root',
      'fullscreen_mode': 0,
      'nodes': [
        for (final (index, name) in _workspaces.indexed)
          {
            'id': 2000 + index,
            'type': 'workspace',
            'name': name,
            'fullscreen_mode': 1,
            'nodes': [
              for (final window in windows)
                if (window.workspace == name && window.group == null)
                  node(window),
              if (windows.any((w) => w.workspace == name && w.group != null))
                {
                  'id': _kGroup,
                  'type': 'con',
                  'window': null,
                  'fullscreen_mode': full.contains(_kGroup) ? 1 : 0,
                  'nodes': [
                    for (final window in windows)
                      if (window.workspace == name && window.group != null)
                        node(window),
                  ],
                },
            ],
          },
      ],
    };
  }
}
