/// `scripts/flutter_test_shard.sh`, which the ci-mirror-flutter-test hooks run.
///
/// A bare `flutter test` on the shared /tmp held a build slot for more than
/// 60 s (2026-11-21), while the suite alone takes 8 s. Here `flutter` is a fake
/// that logs its TMPDIR and its arguments.
library;

import 'dart:io';

import 'package:test/test.dart';

import '../support/script_box.dart';

const _tests = ['a_test.dart', 'b/c_test.dart', 'd_test.dart'];
const _flutter = r'''
#!/bin/bash
printf '%s|%s\n' "${TMPDIR:-}" "$*" >> "$FAKE_LOG"
if [[ "$1" == pub ]]; then
  [[ -n "${FAKE_PUB_FAIL:-}" ]] && exit 1
  [[ -n "${FAKE_OFFLINE_FAIL:-}" && "$*" == *--offline* ]] && exit 1
  exit 0
fi
exit "${FAKE_FLUTTER_FAIL:-0}"
''';

void main() {
  late String home;
  late String checkout;

  setUp(() async {
    home = tempHome();
    checkout = '$home/repo';
    copyScript('scripts/flutter_test_shard.sh', '$checkout/scripts');
    put('$checkout/.pre-commit-config.yaml', '''
      - id: ci-mirror-flutter-test-1
      - id: ci-mirror-flutter-test-2
''');
    for (final name in _tests) {
      put('$checkout/app/test/$name', 'void main() {}\n');
    }
    put('$checkout/app/pubspec.yaml', 'name: x\n');
    await git(checkout, ['init', '-q']);
    putProgram('$home/bin/flutter', _flutter);
    put('$home/bin/cache/flutter.version.json', '{"frameworkVersion": "1"}');
    Directory('$home/shared').createSync();
  });

  Future<Ended> shard(String which, [Map<String, String> env = const {}]) =>
      run(
        ['/bin/bash', '$checkout/scripts/flutter_test_shard.sh', which],
        cwd: checkout,
        env: {
          'HOME': home,
          'PATH': '$home/bin:/usr/bin:/bin',
          'FAKE_LOG': '$home/flutter.log',
          'TMPDIR': '$home/shared',
          'XDG_CACHE_HOME': '$home/cache',
          ...env,
        },
      );
  Future<void> green(String which, [Map<String, String> env = const {}]) async {
    final ended = await shard(which, env);
    expect(ended.code, 0, reason: ended.err);
  }

  /// The TMPDIR and the arguments of each call of `flutter [verb]`.
  List<(String, String)> calls(String verb) => [
    for (final line in read('$home/flutter.log').split('\n'))
      if (line.split('|') case [final tmp, final args]
          when args.startsWith('$verb '))
        (tmp, args),
  ];

  test('a shard has a TMPDIR of its own, and two isolates', () async {
    await green('0/2');
    final (tmp, args) = calls('test').single;
    expect(tmp, isNot(anyOf('', '$home/shared')));
    expect(Directory(tmp).existsSync(), isFalse);
    expect(args, contains('--concurrency=2'));
    expect(args, contains('--no-pub'));
  });

  test('packages resolve only when the pubspec is newer', () async {
    await green('0/2');
    put('$checkout/app/.dart_tool/package_config.json', '{}');
    await green('1/2');
    expect([for (final (_, args) in calls('pub')) args], ['pub get --offline']);
  });

  test('a failed offline resolve goes online', () async {
    await green('0/2', {'FAKE_OFFLINE_FAIL': '1'});
    expect(
      [for (final (_, args) in calls('pub')) args],
      ['pub get --offline', 'pub get'],
    );
  });

  test('packages that do not resolve fail the shard', () async {
    final ended = await shard('0/2', {'FAKE_PUB_FAIL': '1'});
    expect(ended.code, isNot(0));
    expect(ended.err, contains('pub get'));
    expect(calls('test'), isEmpty);
  });

  test('the shards run every file, and each one once', () async {
    await green('0/2');
    await green('1/2');
    final ran = [
      for (final (_, args) in calls('test'))
        ...args.split(' ').where((arg) => arg.endsWith('_test.dart')),
    ];
    expect(ran, unorderedEquals([for (final name in _tests) 'test/$name']));
  });

  test('a green shard is not run again on the same tree', () async {
    await green('0/2');
    final again = await shard('0/2');
    expect(again.code, 0);
    expect(again.err, contains('cached green'));
    expect(calls('test'), hasLength(1));
  });

  for (final (what, path, text) in [
    ('a test', 'repo/app/test/a_test.dart', '// edited\n'),
    // Assets, web/ and tool/ feed the tests too.
    ('an asset', 'repo/app/assets/x.json', '{}'),
    ('Flutter', 'bin/cache/flutter.version.json', '{"frameworkVersion": "2"}'),
  ]) {
    test('a change of $what runs the shard again', () async {
      await green('0/2');
      put('$home/$path', text);
      await green('0/2');
      expect(calls('test'), hasLength(2));
    });
  }

  test('a red shard is never kept', () async {
    for (var i = 0; i < 2; i++) {
      final ended = await shard('0/2', {'FAKE_FLUTTER_FAIL': '1'});
      expect(ended.code, isNot(0));
    }
    expect(calls('test'), hasLength(2));
  });

  test('a busy build queue is told to the caller, and is no green', () async {
    // 75: run the same command again. Any other code is a red test.
    final queued = await shard('0/2', {'FAKE_FLUTTER_FAIL': '75'});
    expect(queued.code, 75);
    expect(queued.err, isNot(contains('FAILED')));
    await green('0/2');
    expect(calls('test'), hasLength(2));
  });

  for (final (which, words) in [('0/3', 'does not match'), ('x', 'I/N')]) {
    test('the shard "$which" is refused', () async {
      // A count that is not the count of the hooks would drop files.
      final ended = await shard(which);
      expect(ended.code, isNot(0));
      expect(ended.err, contains(words));
      expect(calls('test'), isEmpty);
    });
  }

  test('another checkout of the same tree uses the green', () async {
    // The key holds no absolute path, for the worktree of another runner.
    await green('0/2');
    final other = await run(
      ['cp', '-a', checkout, '$home/other'],
      env: {'PATH': '/usr/bin:/bin'},
    );
    expect(other.code, 0, reason: other.err);
    checkout = '$home/other';
    expect((await shard('0/2')).err, contains('cached green'));
    expect(calls('test'), hasLength(1));
  });
}
