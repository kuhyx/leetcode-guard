import 'dart:io';

import 'package:test/test.dart';

import '../support/deploy_box.dart';
import '../support/script_box.dart';

void main() {
  late DeployBox box;
  setUp(() async => box = await DeployBox.make());

  Future<Ended> passes({
    List<String> args = const [],
    Map<String, String> env = const {},
  }) async {
    final ended = await box.deploy(args: args, env: env);
    expect(ended.code, 0, reason: ended.err);
    return ended;
  }

  Future<void> refuses(
    String words, {
    Map<String, String> env = const {},
  }) async {
    final ended = await box.deploy(env: env);
    expect(ended.code, isNot(0));
    expect(ended.err, contains(words));
  }

  test('a clean clone is pulled, installed, restarted and checked', () async {
    final head = await box.push();
    final ended = await passes();
    expect(await box.head(), head);
    expect(box.calls, contains('install.sh'));
    expect(
      box.calls,
      contains(
        'systemctl --user restart leetcode-guard-web.service'
        ' leetcode-coach-relay.service',
      ),
    );
    expect(
      box.calls,
      contains('systemctl --user enable --now leetcode-guard-snapshot.path'),
    );
    expect(ended.err, contains('health OK'));
  });

  test('--force reaches install.sh, a plain run passes nothing', () async {
    await passes();
    expect(box.calls, isNot(contains('install.sh --force')));
    await passes(args: ['--force']);
    expect(box.calls, contains('install.sh --force'));
  });

  test('it never starts the lock, which would open on the screen', () async {
    await passes();
    for (final line in box.calls.split('\n')) {
      if (line.startsWith('systemctl') &&
          line.contains(RegExp(' (re)?start'))) {
        expect(line, isNot(contains(' leetcode-guard.service')));
      }
    }
  });

  test('a changed file refuses the deploy and stays', () async {
    final file = '${box.live}/install.sh';
    put(file, '${read(file)}# mine\n');
    await refuses('dirty');
    expect(read(file), contains('# mine'));
    expect(box.calls, isNot(contains('install.sh')));
  });

  test('an edit of what is not deployed is pulled past and kept', () async {
    // Another session's edit there made a deploy red on 2026-11-21.
    final head = await box.push();
    put('${box.live}/app/README.md', 'mine\n');
    await passes();
    expect(await box.head(), head);
    expect(read('${box.live}/app/README.md'), 'mine\n');
  });

  test('an entry that the coach added to the toolbox stays', () async {
    final head = await box.push();
    put('${box.live}/coach/toolbox.json', 'mine\n');
    final ended = await passes();
    expect(ended.err, contains('coach/toolbox.json holds entries'));
    expect(await box.head(), head);
    expect(read('${box.live}/coach/toolbox.json'), 'mine\n');
  });

  for (final name in ['app/lib/guard/rules.dart', 'app/pubspec.yaml']) {
    test('an edit of $name refuses: half an edit must not go live', () async {
      put('${box.live}/$name', 'mine\n');
      await refuses(name);
      expect(read('${box.live}/$name'), 'mine\n');
      expect(box.calls, isNot(contains('install.sh')));
    });
  }

  test('a new file beside the sources of the guard refuses', () async {
    put('${box.live}/app/lib/guard/more.dart', 'x');
    await refuses('more.dart');
  });

  test('an edit that the pull would overwrite refuses', () async {
    await box.push('app/README.md');
    put('${box.live}/app/README.md', 'mine\n');
    await refuses('');
    expect(read('${box.live}/app/README.md'), 'mine\n');
    expect(box.calls, isNot(contains('install.sh')));
  });

  test('a clone with a commit of its own refuses, with no reset', () async {
    await box.push();
    put('${box.live}/local.txt', 'y');
    await git(box.live, ['add', '.']);
    await git(box.live, ['commit', '-qm', 'local']);
    final local = await box.head();
    await refuses('fast-forward');
    expect(await box.head(), local);
  });

  for (final (name, value, words) in [
    ('FAKE_CURL_FAIL', '8771', 'web'),
    ('FAKE_CURL_FAIL', '8777', 'relay'),
    ('FAKE_DEAD', 'leetcode-guard-harvest.timer', 'harvest.timer'),
    ('FAKE_DEAD', 'leetcode-guard-snapshot.path', 'snapshot.path'),
    ('FAKE_STALE', '1', 'not restarted'),
    ('GUARD_EXIT', '3', '--status ended with 3'),
    // The relay unit, the skill and the Stop hook all start the coach.
    ('COACH_EXIT', '1', 'leetcode-coach does not run'),
  ]) {
    test('a failed check is named: $name=$value', () async {
      await refuses(words, env: {name: value});
    });
  }

  for (final answer in ['1', '2']) {
    test('--status that ends with $answer is an answer, no fault', () async {
      await passes(env: {'GUARD_EXIT': answer});
    });
  }

  test('a second run moves nothing in git', () async {
    await passes();
    final before = await box.head();
    await passes();
    expect(await box.head(), before);
    expect(await git(box.live, ['status', '--porcelain']), isEmpty);
  });

  test('a coach link that leads elsewhere means the old coach', () async {
    final path = '${box.home}/.local/bin/leetcode';
    Link(path).deleteSync();
    link(path, '/usr/bin/true');
    await refuses('does not lead to');
  });

  test('CLAUDE.md names the script, and the release begins with it', () {
    expect(read('$repo/CLAUDE.md'), contains('- deploy: `scripts/release.sh`'));
    final release = read('$repo/scripts/release.sh');
    expect(release.split('\n'), contains(r'"$here/deploy.sh" "$@"'));
    expect(runs('$repo/scripts/release.sh'), isTrue);
    expect(runs('$repo/scripts/deploy.sh'), isTrue);
  });
}
