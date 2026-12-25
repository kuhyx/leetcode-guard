/// run_code: kuhy's JavaScript against the statement's examples
/// (`leetcode_coach/relay/runcode.py`, decision 8).
///
/// The contract allows one process shape here: `node` with a fixed argv, never
/// a shell. kuhy's code is embedded in a generated harness as a JSON string
/// literal and compiled with `new Function`, so a syntax error is told apart
/// from a crash. It runs in a fresh temporary directory under node's
/// permission model: it may read that directory and nothing else, spawns no
/// child, opens no worker. The answer carries printed values only, never
/// node's stderr or a stack trace. The harness silences `console` and
/// `process.stdout.write` and marks its own result lines with a per-run random
/// token, so whatever kuhy's code prints cannot pose as a result.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/coach/relay_examples.dart';
import 'package:leetcode_guard/guard/ledger.dart' show guardLog;

/// The variable that names the node to use.
const nodeEnv = 'LEETCODE_NODE_BIN';

/// The node when PATH has none.
const defaultNode = '/usr/bin/node';

/// How long one run may take.
const Duration runTimeout = Duration(seconds: 5);

/// The most bytes of output that are read.
const int maxOutput = 64 * 1024;

/// The most characters of one shown value.
const maxShown = 200;

/// The `got` of an example that printed nothing.
const noResult = 'no result';

final _errorName = RegExp(r'^[A-Za-z]{1,40}$');
final _digits = RegExp(r'^[0-9]+$');
final _lineEnd = RegExp('\r\n|[\n\r\v\f\x1c\x1d\x1e\x85\u2028\u2029]');
final _slot = RegExp(r'\{(mark|examples|code|name)\}');

const _harness = r'''
const __mark = "{mark}";
const __write = process.stdout.write.bind(process.stdout);
for (const k of ["log", "error", "warn", "info", "debug", "trace", "dir", "table"]) {
  console[k] = () => {};
}
process.stdout.write = () => true;
process.stderr.write = () => true;
const __say = (line) => __write(__mark + " " + line + "\n");
const __name = (e) =>
  e && typeof e.name === "string" && /^[A-Za-z]{1,40}$/.test(e.name)
    ? e.name
    : "Error";
const __examples = {examples};
let __load;
try {
  __load = new Function(
    {code} + "\n;return typeof {name} === 'function' ? {name} : undefined;"
  );
} catch (e) {
  __say("syntax");
  process.exit(0);
}
let __fn;
let __failed = null;
try {
  __fn = __load();
} catch (e) {
  __failed = __name(e);
}
if (__failed === null && typeof __fn !== "function") __failed = "ReferenceError";
for (const ex of __examples) {
  if (__failed !== null) {
    __say(ex.n + " err " + __failed);
    continue;
  }
  try {
    const r = __fn(...ex.args);
    __say(ex.n + " ok " + (r === undefined ? "undefined" : JSON.stringify(r)));
  } catch (e) {
    __say(ex.n + " err " + __name(e));
  }
}
''';

/// [nodeEnv], else `node` from PATH, else [defaultNode].
String nodeBin([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final named = env[nodeEnv];
  if (named != null && named.isNotEmpty) return named;
  for (final folder in (env['PATH'] ?? '').split(':')) {
    if (folder.isEmpty) continue;
    final stat = FileStat.statSync('$folder/node');
    if (stat.type == FileSystemEntityType.file && stat.mode & 0x49 != 0) {
      return '$folder/node';
    }
  }
  return defaultNode;
}

String _shown(String text) => text.runes.length <= maxShown
    ? text
    : '${String.fromCharCodes(text.runes.take(maxShown))}...';

/// The generated `run.js`: every interpolated value is a JSON literal.
String harness(String code, String name, List<Example> found, String mark) {
  final cases = [
    for (final ex in found) {'n': ex.n, 'args': ex.args},
  ];
  final slots = {
    'mark': mark,
    'examples': dumpsPython(cases, ascii: true),
    'code': dumpsPython(code, ascii: true),
    'name': name,
  };
  return _harness.replaceAllMapped(_slot, (m) => slots[m[1]]!);
}

/// `{n: (ok|err, value)}` from the marked lines; null on a syntax error.
Map<int, (String, String)>? _results(List<int> stdout, String mark) {
  final text = const Utf8Decoder(allowMalformed: true)
      .convert(stdout.take(maxOutput).toList());
  final found = <int, (String, String)>{};
  for (final line in text.split(_lineEnd)) {
    final parts = line.split(' ');
    if (parts[0] != mark) continue;
    if (parts.length == 2 && parts[1] == 'syntax') return null;
    if (parts.length < 4 || !_digits.hasMatch(parts[1])) continue;
    final n = int.tryParse(parts[1]);
    if (n != null && (parts[2] == 'ok' || parts[2] == 'err')) {
      found[n] = (parts[2], parts.sublist(3).join(' '));
    }
  }
  return found;
}

Map<String, Object?> _row(Example ex, (String, String)? result) {
  final expected = dumpsPython(ex.expected);
  Map<String, Object?> row(String got, {bool ok = false}) => {
    'n': ex.n,
    'ok': ok,
    'expected': _shown(expected),
    'got': got,
  };
  if (result == null) return row(noResult);
  final (kind, value) = result;
  if (kind == 'err') {
    return row('error: ${_errorName.hasMatch(value) ? value : 'Error'}');
  }
  final String got;
  try {
    got = dumpsPython(loadsPython(value));
  } on FormatException {
    guardLog('example ${ex.n} printed a value that is not JSON');
    return row(_shown(value));
  }
  return row(_shown(got), ok: got == expected);
}

Map<String, Object?> _failed(String error) => {
  'examples': <Object?>[],
  'error': error,
};

/// Runs [argv] in [cwd] and gives the start of its stdout, or null when it ran
/// past [timeout] and was killed. [ProcessException] when it cannot start.
typedef NodeRunner = Future<List<int>?> Function(
  List<String> argv,
  String cwd,
  Duration timeout,
);

/// The real [NodeRunner]: an empty environment but PATH, and no input.
Future<List<int>?> runNode(
  List<String> argv,
  String cwd,
  Duration timeout,
) async {
  final process = await Process.start(
    argv.first,
    argv.sublist(1),
    workingDirectory: cwd,
    environment: const {'PATH': '/usr/bin:/bin'},
    includeParentEnvironment: false,
  );
  unawaited(process.stdin.close().catchError((Object _) {}));
  final out = BytesBuilder();
  final read = process.stdout.listen((chunk) {
    final room = maxOutput - out.length;
    if (room > 0) out.add(chunk.length > room ? chunk.sublist(0, room) : chunk);
  });
  final errors = process.stderr.listen((_) {});
  var late = false;
  await Future.wait<void>([
    read.asFuture<void>(),
    errors.asFuture<void>(),
    process.exitCode,
  ]).timeout(
    timeout,
    onTimeout: () {
      late = true;
      process.kill(ProcessSignal.sigkill);
      return const [];
    },
  );
  if (late) {
    await process.exitCode;
    await read.cancel();
    await errors.cancel();
    return null;
  }
  return out.takeBytes();
}

String _newMark() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// Runs [code] on every parsed example; the contract's `run_code` data.
Future<Map<String, Object?>> runCode(
  String code,
  String statement, {
  String? node,
  Duration timeout = runTimeout,
  NodeRunner runner = runNode,
}) async {
  final (name, found) = parseExamples(statement);
  if (name == null || found.isEmpty) return _failed('no_examples');
  final mark = _newMark();
  final tmp = Directory.systemTemp.createTempSync('leetcode-run-');
  final List<int>? stdout;
  try {
    final script = File('${tmp.path}/run.js')
      ..writeAsStringSync(harness(code, name, found, mark));
    stdout = await runner(
      [
        node ?? nodeBin(),
        '--permission',
        '--allow-fs-read=${tmp.path}',
        '--max-old-space-size=128',
        script.path,
      ],
      tmp.path,
      timeout,
    );
  } on ProcessException catch (error) {
    guardLog('run_code: node could not start: ${error.message}');
    return _failed('node_missing');
  } finally {
    tmp.deleteSync(recursive: true);
  }
  if (stdout == null) {
    guardLog('run_code: node ran past ${timeout.inSeconds} s and was killed');
    return _failed('timeout');
  }
  final results = _results(stdout, mark);
  if (results == null) return _failed('syntax');
  return {
    'examples': [for (final ex in found) _row(ex, results[ex.n])],
    'error': null,
  };
}
