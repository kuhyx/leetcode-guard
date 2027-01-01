import 'dart:io';

import 'package:test/test.dart';

import '../support/script_box.dart';

void main() {
  test('the environment of a git hook does not reach a script', () async {
    final home = tempHome();
    final seen = await run(['/usr/bin/env'], env: {'PATH': '/usr/bin:/bin'});
    expect(seen.out.trim(), 'PATH=/usr/bin:/bin');
    await git(home, ['init', '-q']);
    expect(Directory('$home/.git').existsSync(), isTrue);
  });

  test('no test of a script starts a program past the helper', () {
    // The helper is the one place that keeps GIT_DIR out.
    for (final file in Directory('test/scripts').listSync(recursive: true)) {
      if (file is! File || file.path.endsWith('own_git_test.dart')) continue;
      expect(
        file.readAsStringSync(),
        isNot(contains(RegExp(r'Process\.(run|start)'))),
        reason: file.path,
      );
    }
  });
}
