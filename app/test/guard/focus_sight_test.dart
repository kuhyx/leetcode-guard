import 'package:leetcode_guard/guard/focus_sight.dart';
import 'package:leetcode_guard/hold/i3_scene.dart';
import 'package:test/test.dart';

import 'golden.dart';

I3Scene _scene(String wmClass, String title, {bool focused = true}) => I3Scene(
  windows: [
    I3Window(
      id: 1,
      title: title,
      wmClass: wmClass,
      role: '',
      workspace: '1',
      parent: 0,
      parentIsWorkspace: true,
      focused: focused,
      covered: null,
    ),
  ],
  workspace: '1',
  mode: 'default',
);

const Map<Sight, String> _names = {
  Sight.onTask: 'ON_TASK',
  Sight.away: 'AWAY',
  Sight.beside: 'BESIDE',
};

void main() {
  test('judges a focused window as Python does', () {
    for (final row in golden('study_sights').cast<Map<String, dynamic>>()) {
      final scene = _scene(row['class'] as String, row['title'] as String);
      expect(
        _names[sightOf(scene, held: row['held'] as bool)],
        row['sight'],
        reason: '$row',
      );
    }
  });

  test('nothing focused is away', () {
    final scene = _scene('tutor', '', focused: false);
    expect(sightOf(scene), Sight.away);
  });

  test('one look asks the lock, then i3', () async {
    final log = catchLog();
    var other = false;
    var broken = false;
    final sight = FocusSight(
      scene: () async {
        if (broken) throw StateError('no i3');
        return _scene('leetcode-coach', '');
      },
      otherLock: () => other,
      held: () => true,
    );
    expect(await sight.look(), Sight.beside);
    other = true;
    expect(await sight.look(), Sight.otherLock);
    other = false;
    broken = true;
    expect(await sight.look(), Sight.unknown);
    expect(log.single, contains('cannot check'));
  });
}
