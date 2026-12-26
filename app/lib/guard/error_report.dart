/// Error and slow-wait reports for the app-errors spool (and
/// the part of `gatelock._error_spool` it uses).
///
/// The Python lockers append to the same file, so a line goes out through the
/// C library with `O_APPEND`: `dart:io` seeks to the end and then writes,
/// which can put one writer's line over another's.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/program_end.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// The name the board files this app's reports under.
const errorApp = 'leetcode-guard';

/// The repository a ticket points at.
const errorRepo = 'kuhyx/leetcode-guard';

const _writeOnly = 0x1;
const _create = 0x40;
const _append = 0x400;
const _closeOnExec = 0x80000;
const _everyone = 0x1b6; // 0666, cut down by the umask

@Native<Int32 Function(Pointer<Uint8>, Int32, VarArgs<(Uint32,)>)>(
  symbol: 'open',
  isLeaf: true,
)
external int _open(Pointer<Uint8> path, int flags, int mode);

@Native<IntPtr Function(Int32, Pointer<Uint8>, IntPtr)>(
  symbol: 'write',
  isLeaf: true,
)
external int _write(int descriptor, Pointer<Uint8> bytes, int count);

@Native<Int32 Function(Int32)>(symbol: 'close', isLeaf: true)
external int _close(int descriptor);

/// Adds [text] at the end of [path], whoever else is adding to it.
/// A new file gets [mode], cut down by the umask.
void appendLine(String path, String text, {int mode = _everyone}) {
  final name = Uint8List.fromList([...utf8.encode(path), 0]);
  final descriptor = _open(
    name.address,
    _writeOnly | _create | _append | _closeOnExec,
    mode,
  );
  if (descriptor < 0) throw FileSystemException('cannot open', path);
  try {
    var left = utf8.encode(text);
    while (left.isNotEmpty) {
      final written = _write(descriptor, left.address, left.length);
      if (written <= 0) throw FileSystemException('cannot write', path);
      left = left.sublist(written);
    }
  } finally {
    _close(descriptor);
  }
}

/// The folder the reports wait in until the PC's ingest reads them.
String defaultSpool([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  var base = env['XDG_STATE_HOME'] ?? '';
  if (base.isEmpty) base = '${env['HOME']}/.local/state';
  return '$base/app-errors-spool';
}

/// Writes one app's reports: identical errors once in [window], a cap per
/// minute, and never a throw into the code it watches.
class ErrorReporter {
  /// A reporter for [app]; tests give their own [spool] and [clock].
  new({
    this.app = errorApp,
    this.repo = errorRepo,
    String mark = '',
    String? spool,
    this.build = 0,
    this.version,
    this.clock = DateTime.now,
  }) : mark = mark.isEmpty ? '${app.replaceAll('-', '_')}/' : mark,
       spool = spool ?? defaultSpool();

  /// How long an identical error stays suppressed.
  static const window = Duration(seconds: 30);

  /// Most error reports written per minute.
  static const maxPerMinute = 20;

  /// Most slow-wait reports written per minute.
  static const maxSlowPerMinute = 30;

  /// The app's name, which is also the file's.
  final String app;

  /// The app's repository.
  final String repo;

  /// The source folder that marks the app's own stack frames.
  final String mark;

  /// The folder of the report file.
  final String spool;

  /// The build number in every report.
  final int build;

  /// The version in every report, left out when empty.
  final String? version;

  /// The wall time of the reports and of the limits.
  final DateTime Function() clock;

  final Map<String, DateTime> _seen = {};
  final Map<String, (DateTime, int)> _minutes = {};
  bool _busy = false;

  bool _allowed(String bucket, int cap) {
    final now = clock();
    var (start, count) = _minutes[bucket] ?? (now, 0);
    if (now.difference(start) >= const Duration(minutes: 1)) {
      (start, count) = (now, 0);
    }
    if (count >= cap) return false;
    _minutes[bucket] = (start, count + 1);
    return true;
  }

  void _put(Map<String, Object?> entry) {
    final at = clock().toUtc().toIso8601String();
    entry.addAll({
      // Milliseconds, cut off: what is left of the microseconds goes.
      'at': '${at.substring(0, 23)}Z',
      'repo': repo,
      'mark': mark,
      'build': build,
      if (version case final version? when version.isNotEmpty)
        'version': version,
    });
    final line = '${plainJson(_sorted(entry))}\n';
    Directory(spool).createSync(recursive: true);
    appendLine('$spool/$app.jsonl', line);
  }

  /// [value] with the keys of every map in order.
  static Object? _sorted(Object? value) => switch (value) {
    final Map<String, Object?> map => <String, Object?>{
      for (final key in map.keys.toList()..sort()) key: _sorted(map[key]),
    },
    final List<Object?> list => [for (final one in list) _sorted(one)],
    _ => value,
  };

  /// [path] from the package that holds it: no home folder in a report.
  String shortPath(String path) {
    for (final anchor in const ['site-packages/', 'dist-packages/']) {
      if (path.contains(anchor)) return path.split(anchor).last;
    }
    if (path.contains(mark)) return '$mark${path.split(mark).last}';
    return path
        .split('/')
        .lastWhere((part) => part.isNotEmpty, orElse: () => '');
  }

  static final _frame = RegExp(r'^#\d+\s+(.+) \((.+?):(\d+)(?::\d+)?\)$');

  /// The frames of [stack] as a report shows them, innermost first.
  List<String> frames(StackTrace stack) => [
    for (final line in '$stack'.split('\n'))
      if (_frame.firstMatch(line) case final match?)
        '${shortPath(match[2]!)}:${match[3]} in ${match[1]}',
  ];

  /// `Type: message`, or the message alone when [error] is a text.
  static String _describe(Object error) {
    if (error is String) return error;
    final type = '${error.runtimeType}'.replaceFirst(RegExp('^_'), '');
    final text = '$error';
    return text.startsWith('$type: ') ? text : '$type: $text';
  }

  /// Records [error] (a thrown object or a message) as [kind], unless it is
  /// suppressed.
  void report(String kind, Object error, [StackTrace? stack]) {
    if (_busy) return;
    _busy = true;
    try {
      final text = _describe(error);
      final now = clock();
      final key = '$kind|$text';
      _seen.removeWhere((_, time) => now.difference(time) >= window);
      if (_seen.containsKey(key) || !_allowed('error', maxPerMinute)) return;
      _seen[key] = now;
      _put({
        'kind': kind,
        'error': text,
        'stack': stack == null ? <String>[] : frames(stack),
      });
    } on Object catch (failure) {
      // Never into the code it watches; the log keeps the why.
      guardLog('app-errors: report not written: $failure');
    } finally {
      _busy = false;
    }
  }

  /// Records one wait of [ms] milliseconds on [operation]. [cause] adds what
  /// is known of it: `stack`, `pcStalledMs`.
  void slow(
    String operation,
    int ms, {
    required String waitId,
    String? route,
    bool still = false,
    Map<String, Object?> cause = const {},
  }) {
    try {
      if (!_allowed('slow', maxSlowPerMinute)) return;
      _put({
        'kind': 'perf.slow',
        'error': '$operation waited $ms ms',
        'operation': operation,
        'durationMs': ms,
        'waitId': waitId,
        'still': still,
        if (route != null && route.isNotEmpty) 'route': route,
        ...cause,
      });
    } on Object catch (failure) {
      guardLog('app-errors: slow wait not written: $failure');
    }
  }

  /// For `runZonedGuarded`: reports, and logs what would else be lost. A
  /// reader of the output that has gone (`| head`) is no fault.
  void uncaught(Object error, StackTrace stack) {
    if (readerGone(error)) return;
    report('uncaught.dart', error, stack);
    guardLog('uncaught: $error\n$stack');
  }

  /// For `Isolate.addErrorListener`, whose [message] is the error's text and
  /// its stack's.
  void isolateError(Object? message) {
    if (message case [final Object error, final Object? stack]) {
      final trace = StackTrace.fromString('${stack ?? ''}');
      report('uncaught.isolate', '$error', trace);
      guardLog('uncaught in an isolate: $error\n$trace');
    } else {
      guardLog('app-errors: not an isolate error: $message');
    }
  }
}

/// The process's reporter; null until [installErrors].
ErrorReporter? errorReporter;

/// Makes this process's reporter once and gives it. Only the command line
/// calls it, so that tests never touch the real spool; the caller hooks
/// [ErrorReporter.uncaught] to its zone.
ErrorReporter installErrors([
  ErrorReporter Function() create = ErrorReporter.new,
]) => errorReporter ??= create();
