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
        '#!/bin/bash\necho "$name \$*" >> "\$CALLS"\n'
            '[[ ! -e "\$HOME/$name.fails" ]] || exit 1\n'
            '[[ $name != flutter ]] || { mkdir -p build/web && cd build/web'
            ' && echo > index.html'
            ' && echo \'"useLocalCanvasKit":true\' > flutter_bootstrap.js; }\n',
      );
    }
    putProgram('$home/bin/notify-send', '#!/bin/bash\nexit 0\n');
    for (final name in [
      'lib/main.dart',
      'web/index.html',
      'assets/a',
      'bin/leetcode_guard_desktop.dart',
      'pubspec.yaml',
      'pubspec.lock',
    ]) {
      put('$app/$name', name);
    }
    // Something answers on the port, so no wrapper is started.
    putProgram('$home/bin/curl', '#!/bin/bash\nexit 0\n');
    putProgram(
      '$app/build/cli/bundle/bin/leetcode_guard_desktop',
      '#!/bin/bash\necho "window \$*" >> "\$CALLS"\n',
    );
  });

  /// Runs the launcher.
  Future<Ended> start([List<String> args = const []]) => run(
    ['/bin/bash', '$app/tool/leetcode_guard_app.sh', ...args],
    env: {
      'HOME': home,
      'PATH': '$home/bin:/usr/bin:/bin',
      'CALLS': '$home/calls',
    },
  );

  /// What a launch that worked ran, in order.
  Future<List<String>> launch([List<String> args = const []]) async {
    put('$home/calls', '');
    final ended = await start(args);
    expect(ended.code, 0, reason: ended.err);
    return File('$home/calls').readAsLinesSync();
  }

  const web =
      'flutter build web --release --no-web-resources-cdn --no-wasm-dry-run';
  // bin/ holds several programs, and a call without -t refuses.
  const wrapper =
      'dart build cli -t bin/leetcode_guard_desktop.dart -o build/cli';
  const window = 'window --window-only';

  test('it builds once, then opens without a build', () async {
    expect(await launch(), [web, wrapper, window]);
    expect(await launch(), [window]);
  });

  test('a bundle that draws from the CDN is built again', () async {
    await launch();
    // The window reaches loopback only: this one stayed white (2027-01-02).
    put('$app/build/web/flutter_bootstrap.js', '{"builds":[]}');
    expect(await launch(), [web, window]);
  });

  test('changed sources build again what is made from them', () async {
    await launch();
    put('$app/web/index.html', 'new');
    expect(await launch(), [web, window]);
    put('$app/lib/main.dart', 'new');
    expect(await launch(), [web, wrapper, window]);
  });

  test('--rebuild builds both', () async {
    await launch();
    expect(await launch(['--rebuild']), [web, wrapper, window]);
  });

  test('a failed build opens the older window, and is tried again', () async {
    await launch();
    put('$app/lib/main.dart', 'broken');
    put('$home/flutter.fails', '');
    put('$home/dart.fails', '');
    expect(await launch(), [web, wrapper, window]);
    expect(await launch(), [web, wrapper, window]);
  });

  test('a failed build with nothing to open is an error', () async {
    put('$home/flutter.fails', '');
    final ended = await start();
    expect(ended.code, 1);
    expect(ended.err, contains('the web build failed'));
  });
}
