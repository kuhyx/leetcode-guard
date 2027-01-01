/// `scripts/build_dart.sh` and the commands that it installs, with a fake SDK.
///
/// The script finds its sources beside itself, so each test runs a copy in a
/// throwaway repo. Nothing is compiled and no live copy is touched.
library;

import 'dart:io';

import 'package:test/test.dart';

import '../support/script_box.dart';

// FAKE_FAIL: a call with this text fails. FAKE_EMPTY: it makes no program.
const _dart = r'''
#!/bin/bash
echo "dart $*" >> "$FAKE_LOG"
[[ "$1" == --version ]] && { echo "Dart ${FAKE_VERSION:-1}"; exit 0; }
[[ -n "${FAKE_FAIL:-}" && "$*" == *"$FAKE_FAIL"* ]] && exit 9
[[ -n "${FAKE_EMPTY:-}" && "$*" == *"$FAKE_EMPTY"* ]] && { mkdir -p "$6/bundle"; exit 0; }
name="$(basename "$4" .dart)"
mkdir -p "$6/bundle/bin"
printf '#!/bin/bash\n' > "$6/bundle/bin/$name"
chmod +x "$6/bundle/bin/$name"
''';
const _flutter = r'''
#!/bin/bash
echo "flutter $*" >> "$FAKE_LOG"
[[ "$1" == pub ]] && exit 0
[[ -n "${FAKE_FAIL:-}" && "$*" == *"$FAKE_FAIL"* ]] && exit 9
out=build/linux/x64/release/bundle
mkdir -p "$out"
printf '#!/bin/bash\n' > "$out/leetcode_guard_lock"
chmod +x "$out/leetcode_guard_lock"
''';
const _programs = [
  'bin/leetcode-guard',
  'bin/leetcode-coach',
  'cli/bin/leetcode_guard',
  'cli/bin/leetcode_guard_web',
  'cli/bin/leetcode_coach',
  'cli/bin/leetcode_guard_tray',
  'hold/bin/exercise_hold',
  'lock/leetcode_guard_lock',
];

void main() {
  late String home;
  late String root;
  late String live;
  late String source;
  late Map<String, String> sdk;

  setUp(() {
    home = tempHome();
    root = '$home/copies';
    live = '$root/current';
    source = '$home/repo/app/lib/rules.dart';
    for (final name in [
      'build_dart.sh',
      'leetcode_guard_run.sh',
      'leetcode_coach_run.sh',
    ]) {
      copyScript('scripts/$name', '$home/repo/scripts');
    }
    for (final name in [
      'app/lib/rules.dart',
      'app/bin/leetcode_guard.dart',
      'app/linux/CMakeLists.txt',
      'app/pubspec.yaml',
      'app/pubspec.lock',
      'leetcode_guard/curriculum.json',
      'leetcode_guard/delayed_checks.json',
      'coach/toolbox.json',
      'coach/answer_key.json',
      'coach/clusters.json',
      'coach/SKILL.md',
      'coach/CLAUDE-post-mortem.md',
      'coach/skeletons/DOCS-sql.md',
    ]) {
      put('$home/repo/$name', name);
    }
    putProgram('$home/sdk/dart', _dart);
    putProgram('$home/sdk/flutter', _flutter);
    Directory('$home/proc').createSync();
    sdk = {
      'HOME': home,
      'PATH': '/usr/bin:/bin',
      'FAKE_LOG': '$home/calls.log',
      'BUILD_DART': '$home/sdk/dart',
      'BUILD_FLUTTER': '$home/sdk/flutter',
      'BUILD_PROC_ROOT': '$home/proc',
    };
  });

  Future<Ended> build({
    List<String> args = const [],
    Map<String, String> env = const {},
  }) => run(
    ['$home/repo/scripts/build_dart.sh', ...args, root],
    env: {...sdk, ...env},
  );
  String current() => resolved(live).split('/').last;
  List<String> copies() => names(root)
    ..remove('current')
    ..remove('.lock');
  int builds() => ' build '.allMatches(read('$home/calls.log')).length;

  /// Builds, expects success and gives the name of the live copy.
  Future<String> built({
    List<String> args = const [],
    Map<String, String> env = const {},
  }) async {
    final ended = await build(args: args, env: env);
    expect(ended.code, 0, reason: ended.err);
    return current();
  }

  test('the copy holds every program and every shared file', () async {
    await built();
    for (final program in _programs) {
      expect(runs('$live/$program'), isTrue, reason: program);
    }
    expect(read('$live/share/skeletons/DOCS-sql.md'), isNotEmpty);
    expect(names(resolved('$live/share')), [
      'CLAUDE-post-mortem.md',
      'SKILL.md',
      'answer_key.json',
      'clusters.json',
      'curriculum.json',
      'delayed_checks.json',
      'skeletons',
      'toolbox.json',
    ]);
  });

  test('nothing new costs no build', () async {
    final first = await built();
    final before = builds();
    expect(await built(), first);
    expect(builds(), before);
  });

  for (final (what, file, env) in [
    ('a source', 'app/lib/rules.dart', <String, String>{}),
    ('the clusters', 'coach/clusters.json', <String, String>{}),
    ('a skeleton', 'coach/skeletons/DOCS-sql.md', <String, String>{}),
    ('the SDK', null, {'FAKE_VERSION': '2'}),
  ]) {
    test('a change of $what makes a new copy', () async {
      final first = await built();
      if (file != null) put('$home/repo/$file', 'new');
      final second = await built(env: env);
      expect(second, isNot(first));
      expect(copies(), unorderedEquals([first, second]));
    });
  }

  test('--force never touches the copy that may run', () async {
    final first = await built();
    final second = await built(args: ['--force']);
    expect(second, startsWith('$first.'));
    expect(copies(), contains(first));
    expect(await built(), second);
  });

  for (final broken in [
    'bin/leetcode_guard.dart',
    'leetcode_guard_web',
    'leetcode_coach',
    'leetcode_guard_tray',
    'exercise_hold',
    'linux',
  ]) {
    test('a failed build of $broken changes nothing', () async {
      // The builds run side by side; the failure of each must count.
      final first = await built();
      put(source, 'broken');
      final ended = await build(env: {'FAKE_FAIL': broken});
      expect(ended.code, isNot(0));
      expect(ended.err, contains(broken));
      expect(current(), first);
    });
  }

  test('a build without its program does not go live', () async {
    final first = await built();
    put(source, 'new');
    final ended = await build(
      args: ['--force'],
      env: {'FAKE_EMPTY': 'exercise_hold'},
    );
    expect(ended.code, isNot(0));
    expect(ended.err, contains('made no hold/bin/exercise_hold'));
    expect(current(), first);
  });

  test('old copies go, except one that still runs', () async {
    final made = <String>[];
    Future<void> make(List<String> texts) async {
      for (final text in texts) {
        put(source, text);
        made.add(await built());
      }
    }

    await make(['a', 'b', 'c']);
    expect(copies(), unorderedEquals(made.sublist(1)));
    link('$home/proc/123/exe', '$root/${made[1]}/lock/leetcode_guard_lock');
    await make(['d', 'e']);
    expect(copies(), unorderedEquals([made[1], ...made.sublist(3)]));
  });

  for (final code in [0, 3, 75]) {
    test(
      'the command line ends with $code: only 75 opens the window',
      () async {
        await built();
        for (final (program, name, end) in [
          ('cli/bin/leetcode_guard', 'cli', code),
          ('lock/leetcode_guard_lock', 'lock', 4),
        ]) {
          putProgram(
            '${resolved(live)}/$program',
            '#!/bin/bash\necho "$name \$*" >> "$home/run.log"\nexit $end\n',
          );
        }
        link('$home/leetcode-guard', '$live/bin/leetcode-guard');
        final ended = await run([
          '$home/leetcode-guard',
          '--production',
          '--evening',
        ], env: sdk);
        expect(ended.code, code == 75 ? 4 : code);
        expect(read('$home/run.log').trim().split('\n'), [
          'cli --production --evening',
          if (code == 75) 'lock --production --evening',
        ]);
      },
    );
  }

  test('the coach command runs the program of its copy', () async {
    await built();
    const program = 'cli/bin/leetcode_coach';
    putProgram('$live/$program', '#!/bin/bash\necho "\$0 \$*"\nexit 3\n');
    final ended = await run([
      '$live/bin/leetcode-coach',
      'fetch',
      'two sum',
    ], env: sdk);
    expect(ended.code, 3);
    expect(ended.out, '${resolved(live)}/$program fetch two sum\n');
  });

  test('a retry builds only what the failed pass did not', () async {
    // A build that waited too long for its turn must not cost the others again.
    expect((await build(env: {'FAKE_FAIL': 'exercise_hold'})).code, isNot(0));
    final before = builds();
    await built();
    expect(builds(), before + 1);
    expect(runs('$live/hold/bin/exercise_hold'), isTrue);
  });

  for (final force in [true, false]) {
    test(
      'a retry ${force ? 'by --force' : 'after a change'} builds all',
      () async {
        expect(
          (await build(env: {'FAKE_FAIL': 'exercise_hold'})).code,
          isNot(0),
        );
        final before = builds();
        if (!force) put(source, 'new');
        await built(args: [if (force) '--force']);
        expect(builds(), before * 2);
      },
    );
  }
}
