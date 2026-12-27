import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/hold/i3_scene.dart';

void main() {
  test('reads windows, floats and fullscreen, and leaves the bar out', () {
    Map<String, Object?> con(
      int id, {
      int full = 0,
      List<Object?> nodes = const [],
      Map<String, Object?> more = const {},
    }) => {
      'id': id,
      'type': 'con',
      'window': null,
      'fullscreen_mode': full,
      'nodes': nodes,
      ...more,
    };

    final scene = I3Scene.parse(
      tree: {
        'id': 1,
        'type': 'root',
        'fullscreen_mode': 0,
        'nodes': [
          con(
            2,
            more: {'type': 'dockarea'},
            nodes: [
              con(3, more: {'window': 33}),
            ],
          ),
          con(
            4,
            full: 1,
            more: {'type': 'workspace', 'name': 'exercise'},
            nodes: [
              con(
                5,
                full: 1,
                nodes: [
                  con(
                    6,
                    more: {
                      'window': 66,
                      'name': 'Two Sum - LeetCode',
                      'focused': true,
                      'window_properties': {
                        'class': 'Helium',
                        'window_role': 'browser',
                      },
                    },
                  ),
                ],
              ),
              con(
                7,
                more: {
                  'window': 77,
                  'floating_nodes': [
                    con(8, full: 1, more: {'window': 88}),
                  ],
                },
              ),
            ],
          ),
        ],
      },
      workspaces: [
        {'name': '1', 'focused': false},
        {'name': 'exercise', 'focused': true},
      ],
      bindingState: {'name': 'default'},
    );

    expect(scene.workspace, 'exercise');
    expect(scene.workspaces, ['1', 'exercise']);
    expect(scene.mode, 'default');
    expect(scene.windows.map((window) => window.id), [6, 7, 8]);
    final page = scene.window(6)!;
    expect(
      (page.title, page.wmClass, page.role, page.workspace, page.focused),
      ('Two Sum - LeetCode', 'Helium', 'browser', 'exercise', true),
    );
    expect((page.parent, page.parentIsWorkspace, page.covered), (5, false, 5));
    final plain = scene.window(7)!;
    expect((plain.title, plain.wmClass, plain.role), ('', '', ''));
    // The workspace calls itself fullscreen; that covers nothing.
    expect((plain.parentIsWorkspace, plain.covered), (true, null));
    expect(scene.window(8)!.covered, 8);
    expect(scene.window(99), null);
  });
}
