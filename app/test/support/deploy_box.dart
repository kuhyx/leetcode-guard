/// The throwaway deployment that the tests of `scripts/deploy.sh` run against.
///
/// Never the real one: the live clone is a throwaway clone, and `systemctl`
/// and `curl` are fakes on the PATH that log every call. The fake install.sh
/// in the clone only says that it ran; the lock's cgroup is a folder.
library;

import 'dart:io';

import 'script_box.dart';

// `show ... ActiveEnterTimestamp` answers "now", so the check for a fresh
// start passes unless FAKE_STALE is set. `is-active` fails for the unit named
// in FAKE_DEAD. MemorySwapMax of the lock reads FAKE_SWAP_MAX.
const _systemctl = r'''
#!/bin/bash
echo "systemctl $*" >> "$FAKE_LOG"
case "$*" in
  *is-active*) [[ -n "${FAKE_DEAD:-}" && "$*" == *"$FAKE_DEAD"* ]] && exit 3; echo active ;;
  *ActiveEnterTimestamp*) if [[ -n "${FAKE_STALE:-}" ]]; then echo @1; else echo "@$(date +%s)"; fi ;;
  *NextElapse*) echo "NextElapseUSecRealtime="; echo "NextElapseUSecMonotonic=1min" ;;
  *MemorySwapMax*) echo "${FAKE_SWAP_MAX-0}" ;;
  *ControlGroup*) echo /lock ;;
esac
''';
const _curl = r'''
#!/bin/bash
echo "curl $*" >> "$FAKE_LOG"
[[ -n "${FAKE_CURL_FAIL:-}" && "$*" == *"$FAKE_CURL_FAIL"* ]] && exit 7
case "$*" in
  *8771*) echo '{"ok": true, "service": "leetcode-guard-web"}' ;;
  *) echo '{"beat": 1}' ;;
esac
''';

/// One deployment: a bare origin, a clean live clone of it, and the fakes.
final class DeployBox {
  new _(this.home);

  /// The home folder; all the rest is below it.
  final String home;

  /// The clone that is live.
  String get live => '$home/live';

  /// Every call of a fake.
  String get calls => read('$home/calls.log');

  /// Makes the deployment.
  static Future<DeployBox> make() async {
    final home = tempHome();
    final seed = '$home/seed';
    Directory(seed).createSync();
    await git(seed, ['init', '-q', '-b', 'main']);
    putProgram(
      '$seed/install.sh',
      '#!/bin/bash\necho "install.sh \$*" >> "\$FAKE_LOG"\n',
    );
    for (final name in [
      'app/README.md',
      'app/pubspec.yaml',
      'app/lib/guard/rules.dart',
      'coach/SKILL.md',
      'coach/toolbox.json',
      'scripts/leetcode',
    ]) {
      put('$seed/$name', 'one\n');
    }
    await git(seed, ['add', '.']);
    await git(seed, ['commit', '-qm', 'one']);
    await git(home, ['clone', '-q', '--bare', seed, '$home/origin.git']);
    final box = DeployBox._(home);
    await git(home, ['clone', '-q', '$home/origin.git', box.live]);
    putProgram('$home/bin/systemctl', _systemctl);
    putProgram('$home/bin/curl', _curl);
    put('$home/cgroup/lock/memory.swap.max', '0\n');
    put('$home/calls.log', '');
    fakeGuard(home);
    fakeCoach(home);
    link('$home/.claude/skills/leetcode', '${box.live}/coach');
    link('$home/.local/bin/leetcode', '${box.live}/scripts/leetcode');
    link('$home/.local/bin/leetcode-coach', '$home/$liveCoach');
    return box;
  }

  /// Pushes a commit with [name] to the origin; gives its hash.
  Future<String> push([String name = 'new.txt']) async {
    final work = '$home/work';
    await git(home, ['clone', '-q', '$home/origin.git', work]);
    put('$work/$name', 'x');
    await git(work, ['add', '.']);
    await git(work, ['commit', '-qm', 'two']);
    await git(work, ['push', '-q', 'origin', 'main']);
    return await git(work, ['rev-parse', 'HEAD']);
  }

  /// The commit that is live.
  Future<String> head() => git(live, ['rev-parse', 'HEAD']);

  /// Runs deploy.sh, with [env] on top of the fakes.
  Future<Ended> deploy({
    List<String> args = const [],
    Map<String, String> env = const {},
  }) => run(
    ['$repo/scripts/deploy.sh', ...args],
    env: {
      'HOME': home,
      'PATH': '$home/bin:/usr/bin:/bin',
      'FAKE_LOG': '$home/calls.log',
      'DEPLOY_LIVE_DIR': live,
      'DEPLOY_HEALTH_TIMEOUT': '1',
      'DEPLOY_CGROUP_ROOT': '$home/cgroup',
      'GIT_CONFIG_NOSYSTEM': '1',
      ...env,
    },
  );
}
