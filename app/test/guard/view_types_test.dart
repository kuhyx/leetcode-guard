import 'package:leetcode_guard/guard/view_types.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('a new list and unwired hooks are those of Python', () {
    final row = golden('view_types').single as Map<String, dynamic>;
    final list = ProblemList();
    expect({
      'lines': list.lines,
      'rework_live': list.reworkLive,
      'shown': list.shown,
      'fitted': [list.fitted.$1, list.fitted.$2],
    }, row['list']);
    const hooks = ViewHooks();
    expect({
      'on_open': hooks.onOpen,
      'on_reveal': hooks.onReveal,
      'on_escape': hooks.onEscape,
      'on_rework': hooks.onRework,
      'on_learn': hooks.onLearn,
    }, row['hooks']);
  });
}
