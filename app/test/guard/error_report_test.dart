import 'dart:io';

import 'package:leetcode_guard/guard/error_report.dart';
import 'package:leetcode_guard/guard/exit_codes.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

class ValueError implements Exception {
  @override
  String toString() => 'bad';
}

void main() {
  final start = DateTime.fromMicrosecondsSinceEpoch(
    1798111801000999,
    isUtc: true,
  );
  var now = start;

  setUp(() => now = start);

  ErrorReporter reporter(String spool, {String? version, int build = 0}) =>
      ErrorReporter(
        spool: spool,
        version: version,
        build: build,
        clock: () => now,
      );

  List<String> lines(String spool) =>
      File('$spool/$errorApp.jsonl').readAsLinesSync();

  test('writes the bytes Python writes, under the same limits', () {
    final steps = golden('error_steps').cast<Map<String, dynamic>>();
    for (final row in golden('error_spool').cast<Map<String, dynamic>>()) {
      final spool = '${tempHome().home}/new';
      final one = reporter(
        spool,
        version: row['version'] as String?,
        build: row['build'] as int,
      );
      for (final step in steps) {
        final after = (step['after'] as num) * 1000000;
        now = start.add(Duration(microseconds: after.round()));
        final args = step['arguments'] as Map<String, dynamic>;
        if (step['call'] == 'report') {
          one.report(args['kind'] as String, args['error'] as String);
        } else {
          one.slow(
            args['operation'] as String,
            args['ms'] as int,
            waitId: args['wait_id'] as String,
            route: args['route'] as String?,
            still: args['still'] as bool? ?? false,
            cause: args['cause'] as Map<String, dynamic>? ?? const {},
          );
        }
      }
      expect(File('$spool/$errorApp.jsonl').readAsStringSync(), row['text']);
    }
  });

  test('names frames as Python does', () {
    final one = reporter('unused');
    for (final row in golden('error_frames').cast<Map<String, dynamic>>()) {
      expect('${one.shortPath(row['path'] as String)}:12 in run', row['frame']);
    }
  });

  test('has the exit codes and names of Python', () {
    final row = golden('exit_codes').single as Map<String, dynamic>;
    expect(
      [exitOk, exitLocked, exitUnverifiable, errorApp, errorRepo],
      [row['ok'], row['locked'], row['unverifiable'], row['app'], row['repo']],
    );
  });

  test('a thrown object carries its type and its stack', () {
    final spool = tempHome().home;
    final one = reporter(spool);
    final stack = StackTrace.fromString(
      '#0      run.<anonymous closure> '
      '(package:leetcode_guard/guard/gate.dart:12:5)\n'
      '<asynchronous suspension>\n'
      '#1      main (file:///home/u/x/tool.dart:3)\n',
    );
    one
      ..report('k', ValueError(), stack)
      ..report('k', Exception('x'));
    final wanted = [
      '"error": "ValueError: bad", "kind": "k", "mark": "leetcode_guard/"',
      '"repo": "$errorRepo"',
      '"stack": ["leetcode_guard/guard/gate.dart:12 in run.<anonymous closure>"',
      '"tool.dart:3 in main"]}',
    ];
    expect(lines(spool).first, stringContainsInOrder(wanted));
    expect(lines(spool).last, contains('"error": "Exception: x"'));
  });

  test('takes zone and isolate errors', () {
    final log = catchLog();
    final spool = tempHome().home;
    reporter(spool)
      ..uncaught(StateError('gone'), StackTrace.empty)
      ..isolateError(['boom', '#0      f (package:a/b.dart:1:2)'])
      ..isolateError(['no stack', null])
      ..isolateError('nonsense');
    expect(lines(spool), hasLength(3));
    expect(lines(spool)[0], contains('"kind": "uncaught.dart"'));
    expect(lines(spool)[1], contains('"stack": ["b.dart:1 in f"]'));
    expect(log, hasLength(4));
  });

  test('a reader of the output that has gone is no error', () {
    final log = catchLog();
    final spool = tempHome().home;
    const gone = FileSystemException('writeFrom failed', '', OSError('', 32));
    reporter(spool).uncaught(gone, StackTrace.empty);
    expect(File('$spool/$errorApp.jsonl').existsSync(), isFalse);
    expect(log, isEmpty);
  });

  test('a spool it cannot write only goes to the log', () {
    final log = catchLog();
    final home = tempHome().home;
    put('$home/file', 'x');
    Directory('$home/dir/$errorApp.jsonl').createSync(recursive: true);
    reporter('$home/file').report('k', 'a');
    reporter('$home/dir')
      ..report('k', 'b')
      ..slow('op', 1, waitId: 'w');
    // Every write to /dev/full fails.
    Link('$home/full/$errorApp.jsonl').createSync('/dev/full', recursive: true);
    reporter('$home/full').report('k', 'c');
    expect(log, hasLength(4));
    expect(log.last, contains('cannot write'));
  });

  test('never loses a line another writer added', () async {
    final spool = tempHome().home;
    final file = File('$spool/$errorApp.jsonl');
    const append =
        'import sys\n'
        'for n in range(2000):\n'
        '    with open(sys.argv[1], "a") as out: out.write("py\\n")\n';
    final python = await Process.start('python3', ['-c', append, file.path]);
    for (var n = 0; n < 2000; n++) {
      now = start.add(Duration(minutes: n));
      reporter(spool).report('k', 'dart $n');
    }
    expect(await python.exitCode, 0);
    final all = file.readAsLinesSync();
    expect(all.where((line) => line == 'py'), hasLength(2000));
    expect(all, hasLength(4000));
  });

  test('finds the spool where Python looks', () {
    expect(
      defaultSpool({'XDG_STATE_HOME': '/s', 'HOME': '/h'}),
      '/s/app-errors-spool',
    );
    expect(
      defaultSpool({'XDG_STATE_HOME': '', 'HOME': '/h'}),
      '/h/.local/state/app-errors-spool',
    );
    expect(defaultSpool(), endsWith('/app-errors-spool'));
    expect(ErrorReporter().spool, defaultSpool());
  });

  test('installs one reporter', () {
    final before = errorReporter;
    addTearDown(() => errorReporter = before);
    errorReporter = null;
    final first = installErrors(() => reporter('unused'));
    expect(installErrors(), same(first));
  });
}
