import 'package:test/test.dart';

import '../support/script_box.dart';

void main() {
  for (final (deploy, calls) in [
    (
      0,
      [
        'deploy.sh --force',
        'store.sh release-all com.kuhy.leetcode_guard --detach',
      ],
    ),
    (1, ['deploy.sh --force']),
  ]) {
    test('the phone ships only after the PC: deploy ends $deploy', () async {
      final home = tempHome();
      copyScript('scripts/release.sh', home);
      for (final (name, code) in [('deploy.sh', deploy), ('store.sh', 0)]) {
        putProgram(
          '$home/$name',
          '#!/bin/sh\necho "$name \$*" >>"\$CALLS"\nexit $code\n',
        );
      }
      final ended = await run(
        ['$home/release.sh', '--force'],
        env: {
          'PATH': '/usr/bin:/bin',
          'CALLS': '$home/calls',
          'RELEASE_STORE': '$home/store.sh',
        },
      );
      expect(ended.code, deploy);
      expect(read('$home/calls').trim().split('\n'), calls);
    });
  }
}
