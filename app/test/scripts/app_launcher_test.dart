import 'dart:io';

import 'package:test/test.dart';

import '../support/script_box.dart';

void main() {
  late String home;
  late String app;

  setUp(() {
    home = tempHome();
    app = '$home/app';
    copyScript('app/tool/leetcode_guard_app.sh', '$app/tool');
    for (final name in ['flutter', 'dart']) {
      putProgram(
        '$home/bin/$name',
        '#!/bin/bash\necho "$name \$*" >> "\$CALLS"\n',
      );
    }
    // Something answers on the port, so no wrapper is started.
    putProgram('$home/bin/curl', '#!/bin/bash\nexit 0\n');
    putProgram(
      '$app/build/cli/bundle/bin/leetcode_guard_desktop',
      '#!/bin/bash\necho "window \$*" >> "\$CALLS"\n',
    );
  });

  void bundle(String bootstrap) {
    put('$app/build/web/index.html', '<html></html>');
    put('$app/build/web/flutter_bootstrap.js', bootstrap);
  }

  /// What the launcher ran, in order.
  Future<List<String>> launch([List<String> args = const []]) async {
    final ended = await run(
      ['/bin/bash', '$app/tool/leetcode_guard_app.sh', ...args],
      env: {
        'HOME': home,
        'PATH': '$home/bin:/usr/bin:/bin',
        'CALLS': '$home/calls',
      },
    );
    expect(ended.code, 0, reason: ended.err);
    return File('$home/calls').readAsLinesSync();
  }

  const webBuild =
      'flutter build web --release --no-web-resources-cdn --no-wasm-dry-run';
  const window = 'window --window-only';
  const local = '_flutter.buildConfig = {"useLocalCanvasKit":true};';

  test('a bundle with its own CanvasKit opens without a build', () async {
    bundle(local);
    expect(await launch(), [window]);
  });

  test('a bundle that draws from the CDN is built again', () async {
    // The window reaches loopback only: this one stayed white (2027-01-02).
    bundle('_flutter.buildConfig = {"builds":[]};');
    expect(await launch(), [webBuild, window]);
  });

  test('a missing bundle is built', () async {
    expect(await launch(), [webBuild, window]);
  });

  test('--rebuild names the program among the several in bin/', () async {
    bundle(local);
    expect(await launch(['--rebuild']), [
      webBuild,
      'dart build cli -t bin/leetcode_guard_desktop.dart -o build/cli',
      window,
    ]);
  });
}
