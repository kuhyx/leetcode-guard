/// The claim a full-screen locker publishes while it holds the screen, and how
/// the other lockers' claims are read (`_claims.py`).
///
/// The Python lockers read and write the same files. A claim is alive while
/// its owner holds the `flock` on it, whatever its text says.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// The folder of the claims inside the runtime folder.
const claimsFolder = 'claims';

/// What Python's `open` asks for: 0666, which the umask then cuts.
const sharedMode = 0x1B6;

/// One app's declared intent to hold the screen.
class Claim {
  /// A claim as its file holds it.
  const new({
    required this.app,
    required this.rank,
    required this.pid,
    required this.started,
    required this.grab,
    required this.disableVt,
    required this.instanceId,
    this.grabHeld = false,
    this.released = '',
  });

  /// The app's name.
  final String app;

  /// The priority; higher wins.
  final int rank;

  /// The owner's process id.
  final int pid;

  /// When it was made, as [utcIso] writes it.
  final String started;

  /// The grab the app takes: `none`, `local` or `global`.
  final String grab;

  /// Whether the app turns VT switching off.
  final bool disableVt;

  /// Names the arbiter: one process may hold two.
  final String instanceId;

  /// Whether the X grab is held now.
  final bool grabHeld;

  /// An agent release only: the instance id of the lock it lets go of.
  final String released;

  /// This claim with the X grab [held] or not.
  Claim withGrab({required bool held}) => Claim(
    app: app,
    rank: rank,
    pid: pid,
    started: started,
    grab: grab,
    disableVt: disableVt,
    instanceId: instanceId,
    grabHeld: held,
    released: released,
  );

  /// How firmly the grab holds; one nobody knows counts as none.
  int get _strength => switch (grab) {
    'local' => 1,
    'global' => 2,
    _ => 0,
  };

  /// Whether this app locks at least as firmly as [other].
  bool atLeastAsStrongAs(Claim other) =>
      _strength >= other._strength && (disableVt || !other.disableVt);

  /// The text of the claim's file.
  String toJson() => plainJson(<String, Object?>{
    'app': app,
    'rank': rank,
    'pid': pid,
    'started': started,
    'grab': grab,
    'disable_vt': disableVt,
    'instance_id': instanceId,
    'grab_held': grabHeld,
    if (released.isNotEmpty) 'released': released,
  });

  /// The claim in [text], or null when it is unusable: a half-written file
  /// must not stop a locker from arming.
  static Claim? fromJson(String text) {
    try {
      if (jsonDecode(text)
          case {
                'app': final Object? app,
                'rank': final Object? rank,
                'pid': final Object? pid,
                'started': final Object? started,
                'grab': final Object? grab,
                'disable_vt': final Object? disableVt,
                'instance_id': final Object? instanceId,
              } &&
              final Map<String, Object?> raw) {
        final kind = _str(grab);
        return Claim(
          app: _str(app),
          rank: _int(rank),
          pid: _int(pid),
          started: _str(started),
          grab: kind,
          disableVt: _bool(disableVt),
          instanceId: _str(instanceId),
          // An old writer had no such key: trust the grab it declares.
          grabHeld: raw.containsKey('grab_held')
              ? _bool(raw['grab_held'])
              : kind != 'none',
          released: raw.containsKey('released') ? _str(raw['released']) : '',
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  /// Higher rank first, then the earlier start, then the lower process id.
  static int order(Claim one, Claim other) {
    if (one.rank != other.rank) return other.rank.compareTo(one.rank);
    final start = one.started.compareTo(other.started);
    return start != 0 ? start : one.pid.compareTo(other.pid);
  }
}

/// Python's `str()`; a list or an object comes out as JSON instead.
String _str(Object? value) => switch (value) {
  final String text => text,
  null => 'None',
  true => 'True',
  false => 'False',
  final double number => pythonFloat(number),
  _ => jsonEncode(value),
};

/// Python's `int()`, with a [FormatException] where that raises.
int _int(Object? value) => switch (value) {
  final int number => number,
  final double number when number.isFinite => number.truncate(),
  final bool flag => flag ? 1 : 0,
  final String text when _digits.hasMatch(text.trim()) => int.parse(
    text.trim().replaceAll('_', ''),
  ),
  _ => throw const FormatException('not a whole number'),
};

final _digits = RegExp(r'^[+-]?\d+(_\d+)*$');

/// Python's truth of a JSON value.
bool _bool(Object? value) => switch (value) {
  null || false || 0 || '' => false,
  final List<Object?> list => list.isNotEmpty,
  final Map<String, Object?> map => map.isNotEmpty,
  _ => true,
};

/// [time] as Python's `datetime.now(tz=UTC).isoformat()` writes it. Claims of
/// one rank are ordered by this text.
String utcIso(DateTime time) {
  final at = time.toUtc();
  String two(int n) => '$n'.padLeft(2, '0');
  final micros = at.millisecond * 1000 + at.microsecond;
  final fraction = micros == 0 ? '' : '.${'$micros'.padLeft(6, '0')}';
  return '${'${at.year}'.padLeft(4, '0')}-${two(at.month)}-${two(at.day)}T'
      '${two(at.hour)}:${two(at.minute)}:${two(at.second)}$fraction+00:00';
}

/// The folder of the claims and the holder lock: `GATELOCK_RUNTIME_DIR`, else
/// `gatelock` under `XDG_RUNTIME_DIR`, else a folder of this user's in the
/// temporary folder.
String defaultRuntimeDir([Map<String, String>? environment, int? userId]) {
  final env = environment ?? Platform.environment;
  if (env['GATELOCK_RUNTIME_DIR'] case final set? when set.isNotEmpty) {
    return set;
  }
  if (env['XDG_RUNTIME_DIR'] case final xdg? when xdg.isNotEmpty) {
    return '$xdg/gatelock';
  }
  return '${_temporaryFolder(env)}/gatelock-${userId ?? _userId()}';
}

/// The first folder Python's `tempfile.gettempdir()` would take.
String _temporaryFolder(Map<String, String> env) =>
    [
      for (final name in ['TMPDIR', 'TEMP', 'TMP']) env[name] ?? '',
    ].firstWhere(
      (path) => path.isNotEmpty && Directory(path).existsSync(),
      orElse: () => '/tmp',
    );

/// The real user id of this process.
int _userId() => int.parse(
  File('/proc/self/status')
      .readAsLinesSync()
      .firstWhere((line) => line.startsWith('Uid:'))
      .split('\t')[1],
);

/// The claim at [path] if its owner lives; else the file is removed. Getting
/// the lock is the proof that the owner is gone.
Claim? _readIfLive(String path) {
  try {
    final lock = FileLock.tryTake(path, create: false);
    if (lock == null) {
      return Claim.fromJson(File(path).readAsStringSync());
    }
    try {
      reapDead(lock, path);
    } finally {
      lock.release();
    }
  } on FileSystemException {
    // Gone, not ours to open, or not text: no claim.
  }
  return null;
}

/// Removes [path], whose dead owner's file [lock] is on, unless the name has
/// gone to a new file since it was opened.
void reapDead(FileLock lock, String path) {
  try {
    if (Link(lock.heldFile).targetSync().endsWith(' (deleted)')) return;
    File(path).deleteSync();
  } on FileSystemException {
    // Somebody else removed it, or this folder is read-only.
  }
}

/// Every claim in [folder] whose owner lives, first in line first. Removes
/// those of dead owners.
List<Claim> liveClaims(String folder) {
  final List<String> paths;
  try {
    paths = [
      for (final entry in Directory(folder).listSync())
        if (entry.path.endsWith('.json')) entry.path,
    ]..sort();
  } on FileSystemException {
    return const [];
  }
  final claims = [for (final path in paths) ?_readIfLive(path)];
  // List.sort is not stable; Python keeps the order of the file names.
  final order = List.generate(claims.length, (i) => i)
    ..sort((a, b) {
      final by = Claim.order(claims[a], claims[b]);
      return by != 0 ? by : a.compareTo(b);
    });
  return [for (final i in order) claims[i]];
}
