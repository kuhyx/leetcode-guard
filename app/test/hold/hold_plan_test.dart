import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/hold/hold_plan.dart';
import 'package:leetcode_guard/hold/i3_scene.dart';
import 'package:leetcode_guard/hold/search_tab.dart';

import 'fake_i3.dart';

I3Scene scene(
  List<I3Window> windows, {
  String workspace = kHoldWorkspace,
  String mode = kHoldMode,
  List<String> workspaces = const [],
}) => I3Scene(
  windows: windows,
  workspace: workspace,
  mode: mode,
  workspaces: workspaces,
);

I3Window coach({
  String workspace = kHoldWorkspace,
  int parent = 10,
  bool parentIsWorkspace = true,
  bool focused = false,
  int? covered,
}) => window(
  id: 2,
  title: 'Claude',
  wmClass: 'leetcode-coach',
  workspace: workspace,
  parent: parent,
  parentIsWorkspace: parentIsWorkspace,
  focused: focused,
  covered: covered,
);

void main() {
  test('only a LeetCode page is the exercise', () {
    for (final (title, fits) in [
      ('Print in Order - LeetCode - Helium', true),
      ('Two Sum - LeetCode \u2014 Mozilla Firefox', true),
      ('leetcode.com/problems/two-sum - Helium', true),
      ('Two Sum - LeetCode - YouTube - Helium', false),
      ('leetcode - Google Search - Helium', false),
      ('', false),
    ]) {
      expect(isExercise(window(title: title)), fits, reason: title);
    }
  });

  test('from a free PC: shortcuts off, then the workspace', () {
    expect(holdSteps(scene([], workspace: '1', mode: 'default')), [
      'mode "exercise"',
      'workspace --no-auto-back-and-forth exercise',
    ]);
  });

  test('without a page yet, a window with no name stays', () {
    expect(holdSteps(scene([window(title: '')])), isEmpty);
  });

  test('a stranger goes aside, a login popup of the page stays', () {
    final steps = holdSteps(
      scene([
        window(covered: 1),
        window(id: 3, title: 'YouTube', focused: true),
        window(id: 4, title: 'Sign in', role: 'pop-up'),
        window(id: 5, title: 'Other', role: 'pop-up', wmClass: 'Firefox'),
        window(id: 6, title: 'Editor', workspace: '4'),
      ]),
      page: 1,
    );
    expect(steps, [
      '[con_id=3] move container to workspace held',
      '[con_id=5] move container to workspace held',
    ]);
  });

  test('our windows come back from another workspace', () {
    expect(
      holdSteps(scene([window(workspace: '2')], workspace: '2'), page: 1),
      [
        '[con_id=1] move container to workspace exercise',
        'workspace --no-auto-back-and-forth exercise',
      ],
    );
  });

  test('one window alone goes fullscreen by itself', () {
    expect(holdSteps(scene([window()]), page: 1), [
      '[con_id=1] fullscreen enable',
      '[con_id=1] focus',
    ]);
    expect(holdSteps(scene([coach()]), coach: 2), [
      '[con_id=2] fullscreen enable',
      '[con_id=2] focus',
    ]);
  });

  test('two windows: together, wrapped, then fullscreen', () {
    expect(holdSteps(scene([window(), coach(parent: 11)]), page: 1, coach: 2), [
      '[con_id=1] mark --replace _exercise_page',
      '[con_id=2] move container to mark _exercise_page',
    ]);
    expect(holdSteps(scene([window(covered: 1), coach()]), page: 1, coach: 2), [
      '[con_id=1] fullscreen disable',
      '[con_id=1] focus',
      'focus parent',
      'split vertical',
    ]);
    expect(
      holdSteps(
        scene([
          window(parentIsWorkspace: false, covered: 1),
          coach(parentIsWorkspace: false),
        ]),
        page: 1,
        coach: 2,
      ),
      [
        '[con_id=10] fullscreen enable',
        '[con_id=2] resize set 35 ppt',
        '[con_id=1] focus',
      ],
    );
  });

  group('the keyboard', () {
    List<String> steps({
      String title = 'Two Sum - LeetCode',
      bool onPage = false,
      bool onCoach = false,
    }) => holdSteps(
      scene([
        window(
          title: title,
          parentIsWorkspace: false,
          covered: 10,
          focused: onPage,
        ),
        coach(parentIsWorkspace: false, covered: 10, focused: onCoach),
      ]),
      page: 1,
      coach: 2,
    );

    test('stays where it is on either window', () {
      expect(steps(onPage: true), isEmpty);
      expect(steps(onCoach: true), isEmpty);
    });

    test('comes back to the page when nothing of ours has it', () {
      expect(steps(), ['[con_id=1] focus']);
    });

    test('goes to the page when that shows another site', () {
      // Or YouTube could run there while the keyboard sits in Claude.
      expect(steps(title: 'YouTube', onCoach: true), ['[con_id=1] focus']);
      expect(steps(title: 'YouTube', onPage: true), isEmpty);
    });
  });

  test('release ends the mode and every fullscreen once', () {
    expect(
      releaseSteps(
        scene([
          window(covered: 10),
          coach(covered: 10),
          window(id: 6, title: 'Film', workspace: '4', covered: 6),
        ]),
        page: 1,
      ),
      ['mode "default"', '[con_id=10] fullscreen disable'],
    );
    expect(releaseSteps(scene([])), ['mode "default"']);
  });

  test('release gives the workspace the lowest free number', () {
    for (final (others, number) in [
      (<String>[], 1),
      (['2', kAsideWorkspace], 1),
      (['1', '2: web', '4'], 3),
    ]) {
      expect(releaseSteps(scene([], workspaces: [...others, kHoldWorkspace])), [
        'mode "default"',
        'rename workspace "exercise" to "$number"',
      ]);
    }
    // Never entered: there is nothing to rename.
    expect(releaseSteps(scene([], workspaces: ['1'])), ['mode "default"']);
  });

  group('the extra tab', () {
    I3Window tab({String workspace = kHoldWorkspace, int? covered}) => window(
      id: 3,
      title: 'DuckDuckGo',
      wmClass: kSearchClass,
      workspace: workspace,
      parentIsWorkspace: false,
      covered: covered,
    );
    I3Window page({String workspace = kHoldWorkspace}) =>
        window(parentIsWorkspace: false, workspace: workspace, covered: 10);
    final claude = coach(parentIsWorkspace: false, covered: 10, focused: true);

    test('takes the place of the page, which goes aside', () {
      expect(
        holdSteps(scene([page(), claude, tab()]), page: 3, coach: 2, behind: 1),
        [
          '[con_id=3] swap container with con_id 1',
          '[con_id=1] move container to workspace held',
          '[con_id=3] focus',
        ],
      );
    });

    test('a swap is enough when the other one waits aside', () {
      expect(
        holdSteps(
          scene([tab(covered: 10), claude, page(workspace: kAsideWorkspace)]),
          page: 1,
          coach: 2,
          behind: 3,
        ),
        ['[con_id=1] swap container with con_id 3', '[con_id=1] focus'],
      );
    });

    test('in front it is no other site: Claude keeps the keyboard', () {
      expect(
        holdSteps(
          scene([tab(covered: 10), claude, page(workspace: kAsideWorkspace)]),
          page: 3,
          coach: 2,
          behind: 1,
        ),
        isEmpty,
      );
    });

    test('the end brings the page back in sight', () {
      expect(
        releaseSteps(
          scene(
            [tab(covered: 10), claude, window(workspace: kAsideWorkspace)],
            workspaces: [kHoldWorkspace, kAsideWorkspace],
          ),
          page: 1,
        ),
        [
          'mode "default"',
          '[con_id=10] fullscreen disable', // or i3 does not let the page in
          '[con_id=1] move container to workspace exercise',
          'rename workspace "exercise" to "1"', // last: the page goes by name
        ],
      );
    });

    test('closed: the page comes back in beside a covered Claude', () {
      expect(
        holdSteps(
          scene([claude, window(workspace: kAsideWorkspace)]),
          page: 1,
          coach: 2,
        ),
        [
          '[con_id=10] fullscreen disable',
          '[con_id=1] move container to workspace exercise',
        ],
      );
    });
  });

  test('a page that opened again goes to the left of Claude', () {
    expect(
      holdSteps(
        scene([
          coach(parentIsWorkspace: false, covered: 10),
          window(parentIsWorkspace: false, covered: 10, focused: true),
        ]),
        page: 1,
        coach: 2,
      ),
      [
        '[con_id=1] swap container with con_id 2',
        '[con_id=2] resize set 35 ppt',
      ],
    );
  });
}
