/// What i3 shows right now, reduced to what the exercise screen needs.
library;

/// One managed window and where it sits.
class I3Window {
  /// A window as found in the tree.
  const new({
    required this.id,
    required this.title,
    required this.wmClass,
    required this.role,
    required this.workspace,
    required this.parent,
    required this.parentIsWorkspace,
    required this.focused,
    required this.covered,
  });

  /// The i3 container id, stable for the life of the window.
  final int id;

  /// The window title.
  final String title;

  /// `WM_CLASS`, the class half.
  final String wmClass;

  /// `WM_WINDOW_ROLE`; Chromium says `pop-up` for `window.open` windows.
  final String role;

  /// The workspace it is on.
  final String workspace;

  /// The id of the container around it.
  final int parent;

  /// Whether that container is the workspace itself, which i3 cannot make
  /// fullscreen (it answers "success" and does nothing).
  final bool parentIsWorkspace;

  /// Whether it has the keyboard.
  final bool focused;

  /// Which container covers the screen with this window in it: the window's
  /// own id, its parent's id, another ancestor's, or null when none does.
  final int? covered;
}

/// Every window, the workspace in front and the active binding mode.
class I3Scene {
  /// A scene; see [I3Scene.parse].
  const new({
    required this.windows,
    required this.workspace,
    required this.mode,
    this.workspaces = const [],
  });

  /// Reads `get_tree`, `get_workspaces` and `get_binding_state` answers.
  factory parse({
    required Object? tree,
    required Object? workspaces,
    required Object? bindingState,
  }) {
    final windows = <I3Window>[];
    _walk(tree! as Map<String, Object?>, windows, '', 0, false, null);
    var front = '';
    final names = <String>[];
    for (final workspace in workspaces! as List<Object?>) {
      final entry = workspace! as Map<String, Object?>;
      names.add('${entry['name']}');
      if (entry['focused'] == true) front = names.last;
    }
    final state = bindingState! as Map<String, Object?>;
    return I3Scene(
      windows: windows,
      workspace: front,
      mode: '${state['name']}',
      workspaces: names,
    );
  }

  /// Every managed window, docks (the bar) left out.
  final List<I3Window> windows;

  /// The workspace in front.
  final String workspace;

  /// The active binding mode, `default` outside the exercise.
  final String mode;

  /// The name of every workspace, an empty one in front included.
  final List<String> workspaces;

  /// The window with container [id], or null when it is gone.
  I3Window? window(int? id) =>
      windows.where((window) => window.id == id).firstOrNull;

  static void _walk(
    Map<String, Object?> node,
    List<I3Window> found,
    String workspace,
    int parent,
    bool parentIsWorkspace,
    int? covered,
  ) {
    final type = node['type'];
    if (type == 'dockarea') return;
    final id = node['id']! as int;
    final isWorkspace = type == 'workspace';
    // i3 calls every workspace itself fullscreen; that covers nothing.
    final covers =
        !isWorkspace && workspace.isNotEmpty && node['fullscreen_mode'] != 0;
    final around = covered ?? (covers ? id : null);
    if (node['window'] != null) {
      final properties =
          node['window_properties'] as Map<String, Object?>? ?? const {};
      found.add(
        I3Window(
          id: id,
          title: '${node['name'] ?? ''}',
          wmClass: '${properties['class'] ?? ''}',
          role: '${properties['window_role'] ?? ''}',
          workspace: workspace,
          parent: parent,
          parentIsWorkspace: parentIsWorkspace,
          focused: node['focused'] == true,
          covered: around,
        ),
      );
    }
    for (final key in const ['nodes', 'floating_nodes']) {
      for (final child in node[key] as List<Object?>? ?? const []) {
        _walk(
          child! as Map<String, Object?>,
          found,
          isWorkspace ? '${node['name']}' : workspace,
          id,
          isWorkspace,
          around,
        );
      }
    }
  }
}
