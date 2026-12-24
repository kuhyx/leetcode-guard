/// The tutor's signed files, read to decide with (`_tutor_read.py`,
/// `_tutor_signed.py`).
///
/// `ledger.json` has its minutes, `module_state.json` a row each time a module
/// is finished or taken back. Both are signed row by row with the shared key,
/// so an edited row is seen. The tutor's other files are not signed and are
/// only ever shown.
///
/// "Cannot check" is not "no": every read that fails says so in the log and
/// answers null, never an empty list.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// One signed row, as the file has it.
typedef Row = Map<String, Object?>;

/// The tutor's name for a module.
typedef ModuleKey = (String subject, String module);

/// What a module's newest row says.
class ModuleState {
  /// The state since [at], in seconds since 1970, from [row].
  const new({required this.at, required this.done, required this.row});

  /// When it was written, in seconds since 1970.
  final double at;

  /// Whether the module is finished.
  final bool done;

  /// The row itself.
  final Row row;
}

/// The files in the tutor's folder.
class TutorFiles {
  /// The files in [folder], checked with [key].
  const new(this.folder, this.key);

  /// The rows of finished and reopened modules.
  static const moduleState = 'module_state.json';

  /// No real file comes near this size; a planted one must not fill the memory.
  static const int maxBytes = 32 * 1024 * 1024;

  /// The folder.
  final String folder;

  /// The shared key.
  final HmacKey? key;

  /// The bytes of the file [name], or null (logged). A pipe put in its place
  /// must not make the lock wait, so only a plain file is opened.
  Uint8List? readBytes(String name, {void Function(String line)? log}) {
    final say = log ?? guardLog;
    final path = '$folder/$name';
    final info = FileStat.statSync(path);
    if (info.type != FileSystemEntityType.file) {
      say('tutor file $path is not there or no plain file');
      return null;
    }
    if (info.size > maxBytes) {
      say('tutor file $path is larger than the cap');
      return null;
    }
    try {
      return File(path).readAsBytesSync();
    } on FileSystemException catch (error) {
      say('cannot read tutor file $path: $error');
      return null;
    }
  }

  /// Whether the file [name] is there.
  bool has(String name) => File('$folder/$name').existsSync();

  /// The JSON in the file [name], or null (logged).
  Object? readJson(String name, {void Function(String line)? log}) {
    final bytes = readBytes(name, log: log);
    if (bytes == null) return null;
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException catch (error) {
      (log ?? guardLog)('tutor file $folder/$name is no JSON: $error');
      return null;
    }
  }

  /// The rows of the file [name] whose signature fits, or null (logged).
  ///
  /// A row that does not fit is left out: for minutes that can only pay less.
  /// With [strict] it makes the whole answer null, because a lost state row
  /// could take a module back, and its theory would pay again. Only one that
  /// a newer row of the same module replaces is left out even then.
  List<Row>? signedRows(
    String name, {
    bool strict = false,
    void Function(String line)? log,
  }) {
    final say = log ?? guardLog;
    final key = this.key;
    if (key == null) {
      say('HMAC key unreadable: $folder/$name cannot be checked');
      return null;
    }
    final json = readJson(name, log: log);
    if (json is! Map || json['entries'] is! List) {
      say('tutor file $folder/$name missing or malformed: cannot check');
      return null;
    }
    final good = <Row>[];
    final bad = <Object?>[];
    for (final row in json['entries'] as List) {
      if (row is Row && key.verify(row)) {
        good.add(row);
      } else {
        bad.add(row);
      }
    }
    if (bad.isEmpty) return good;
    if (!strict) {
      say('$folder/$name: ${bad.length} unverified rows ignored');
      return good;
    }
    final latest = moduleStates(good);
    final unknown = bad.where((row) => !_superseded(row, latest)).length;
    if (unknown == 0) return good;
    say('$folder/$name: $unknown unverified rows: cannot check');
    return null;
  }

  /// Whether a good row in [latest] is newer than this unverified [row]. The
  /// tutor moves between PCs with its files and each has its own key, so the
  /// other one's rows never fit here; the tutor signs every module again when
  /// it starts. Such a row could change nothing even if it were real.
  static bool _superseded(Object? row, Map<ModuleKey, ModuleState> latest) {
    if (row is! Row) return false;
    final state = _state(row);
    if (state == null) return false;
    final (key, ModuleState(:at)) = state;
    final newest = latest[key];
    return newest != null && at < newest.at;
  }

  static (ModuleKey, ModuleState)? _state(Row row) => switch (row) {
    {
      'kind': 'module_state',
      'detail': {
        'subject': final String subject,
        'module': final String module,
        'done': final bool done,
        'at': final num at,
      },
    } =>
      ((subject, module), ModuleState(at: at.toDouble(), done: done, row: row)),
    _ => null,
  };

  /// What [row] says of the module [key]; null when it is of another one.
  static ModuleState? stateOf(Row row, ModuleKey key) => switch (_state(row)) {
    (final found, final state) when found == key => state,
    _ => null,
  };

  /// The newest state of every module in [rows]; of two from one moment, the
  /// one further down.
  static Map<ModuleKey, ModuleState> moduleStates(Iterable<Row> rows) {
    final latest = <ModuleKey, ModuleState>{};
    for (final row in rows) {
      if (_state(row) case (final key, final state)
          when state.at >= (latest[key]?.at ?? double.negativeInfinity)) {
        latest[key] = state;
      }
    }
    return latest;
  }
}
