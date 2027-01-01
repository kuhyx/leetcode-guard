/// A throwaway home for the tests of the shell scripts.
///
/// No script gets the environment of the test run: a push from a linked
/// worktree gives `GIT_DIR` to its hooks and so to the tests, and `git init` in
/// a folder of its own then changed the real clone. On 2026-12-25 that clone
/// became bare, with the user "t", two times.
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// The checkout that the scripts under test are in.
final String repo = Directory.current.parent.path;

/// Where the units look for the guard, below the home folder.
const liveGuard = '.local/lib/leetcode-guard/current/bin/leetcode-guard';

/// Where the links and the relay unit look for the coach.
const liveCoach = '.local/lib/leetcode-guard/current/bin/leetcode-coach';

/// How a script ended, and what it said.
final class Ended {
  /// An end with [code], and the words of both streams.
  new(this.code, this.out, this.err);

  /// The exit code.
  final int code;

  /// What it wrote to stdout.
  final String out;

  /// What it wrote to stderr.
  final String err;
}

/// Runs [command] with [env] and nothing else.
Future<Ended> run(
  List<String> command, {
  required Map<String, String> env,
  String? cwd,
}) async {
  final process = await Process.run(
    command.first,
    command.sublist(1),
    environment: env,
    includeParentEnvironment: false,
    workingDirectory: cwd,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  return Ended(
    process.exitCode,
    process.stdout as String,
    process.stderr as String,
  );
}

/// Runs git in [cwd], expects success and gives its words.
Future<String> git(String cwd, List<String> args) async {
  final ended = await run(
    ['git', '-C', cwd, ...args],
    env: {
      'HOME': cwd,
      'PATH': '/usr/bin:/bin',
      'GIT_CONFIG_NOSYSTEM': '1',
      for (final who in ['AUTHOR', 'COMMITTER']) ...{
        'GIT_${who}_NAME': 't',
        'GIT_${who}_EMAIL': 't@t',
      },
    },
  );
  expect(ended.code, 0, reason: '${args.join(' ')}: ${ended.err}');
  return ended.out.trim();
}

/// Throwaway folder of one test; it goes when the test ends.
String tempHome() {
  final folder = Directory.systemTemp.createTempSync('script');
  addTearDown(() => folder.deleteSync(recursive: true));
  return folder.resolveSymbolicLinksSync();
}

/// Writes [text] to [path] and makes its folders.
void put(String path, String text) => File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(text);

/// The text of [path], empty when there is no such file.
String read(String path) {
  final file = File(path);
  return file.existsSync() ? file.readAsStringSync() : '';
}

/// Writes a program.
void putProgram(String path, String body) {
  put(path, body);
  expect(Process.runSync('chmod', ['755', path]).exitCode, 0);
}

/// Copies [path] of the checkout into [folder], with its mode.
void copyScript(String path, String folder) {
  Directory(folder).createSync(recursive: true);
  File('$repo/$path').copySync('$folder/${path.split('/').last}');
}

/// Makes the link [path], and its folder.
void link(String path, String target) =>
    Link(path).createSync(target, recursive: true);

/// Where the link [path] leads in the end.
String resolved(String path) => Link(path).resolveSymbolicLinksSync();

/// Whether the owner may run [path].
bool runs(String path) => FileStat.statSync(path).mode & 0x40 != 0;

/// The names in the folder [path], sorted.
List<String> names(String path) => [
  for (final entry in Directory(path).listSync(followLinks: false))
    entry.path.split('/').last,
]..sort();

/// Puts a guard that logs its arguments where the units look for it.
void fakeGuard(String home) => putProgram('$home/$liveGuard', r'''
#!/bin/bash
echo "guard $*" >> "${GUARD_LOG:-/dev/null}"
exit "${GUARD_EXIT:-0}"
''');

/// Puts a coach that answers 0 where the links and the unit look.
void fakeCoach(String home) => putProgram('$home/$liveCoach', r'''
#!/bin/bash
exit "${COACH_EXIT:-0}"
''');

/// INSTALL_BUILD for install.sh: it logs its arguments and builds nothing.
///
/// The coach that install.sh looks for is there, as after a build.
String fakeBuild(String home) {
  fakeCoach(home);
  putProgram(
    '$home/fake_build.sh',
    '#!/bin/bash\necho "\$*" >> "$home/build.log"\n'
        'exit "\${BUILD_EXIT:-0}"\n',
  );
  return '$home/fake_build.sh';
}
