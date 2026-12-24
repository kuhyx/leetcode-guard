/// The signature shared with the Python lockers (`gatelock.log_integrity`):
/// HMAC-SHA256 over Python's compact, key-sorted, ASCII-only JSON.
///
/// The key is world-readable, so a signature makes an edit visible; it does
/// not stop someone who reads the key.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// The key every locker on this PC signs with.
const defaultKeyPath = '/etc/workout-locker/hmac.key';

/// [value] as `json.dumps(value, sort_keys=True, separators=(",", ":"))`.
String canonicalJson(Object? value) => _ascii(jsonEncode(_sorted(value)));

/// [value] as `json.dumps(value, indent=2)`: how the state files are written.
String indentedJson(Object? value) =>
    _ascii(const JsonEncoder.withIndent('  ').convert(value));

Object? _sorted(Object? value) => switch (value) {
  final Map<String, Object?> map => {
    for (final key in map.keys.toList()..sort()) key: _sorted(map[key]),
  },
  final List<Object?> list => [for (final item in list) _sorted(item)],
  _ => value,
};

/// Python escapes all but printable ASCII; the line ends are the indent's.
String _ascii(String json) => json.replaceAllMapped(
  RegExp(r'[^\n -~]'),
  (m) => '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
);

/// The signing key. Null stands for "cannot be read" wherever one is passed:
/// that is a broken installation, not a forgery, and must stay apart from it.
class HmacKey {
  /// A key made of [bytes], without the white space around them.
  new(List<int> bytes) : _hmac = Hmac(sha256, _strip(bytes));

  /// The key in [path]; null when it cannot be read.
  static HmacKey? read([String path = defaultKeyPath]) {
    try {
      return HmacKey(File(path).readAsBytesSync());
    } on FileSystemException {
      return null;
    }
  }

  final Hmac _hmac;

  static List<int> _strip(List<int> bytes) {
    bool blank(int byte) => byte == 32 || (byte >= 9 && byte <= 13);
    final start = bytes.indexWhere((byte) => !blank(byte));
    if (start < 0) return const [];
    return bytes.sublist(start, bytes.lastIndexWhere((b) => !blank(b)) + 1);
  }

  /// The signature of [entry], which holds no `hmac` yet.
  String sign(Map<String, Object?> entry) =>
      _hmac.convert(ascii.encode(canonicalJson(entry))).toString();

  /// Whether the `hmac` in [entry] fits the rest of it.
  bool verify(Map<String, Object?> entry) =>
      entry['hmac'] is String &&
      entry['hmac'] == sign({...entry}..remove('hmac'));
}

/// [time] as Python's `isoformat()` writes it, with the local offset.
String isoLocal(DateTime time) {
  final here = time.toLocal();
  String two(int n) => '$n'.padLeft(2, '0');
  final micros = here.millisecond * 1000 + here.microsecond;
  final fraction = micros == 0 ? '' : '.${'$micros'.padLeft(6, '0')}';
  final offset = here.timeZoneOffset.inMinutes;
  final zone =
      '${offset < 0 ? '-' : '+'}${two(offset.abs() ~/ 60)}:'
      '${two(offset.abs() % 60)}';
  return '${'${here.year}'.padLeft(4, '0')}-${two(here.month)}-'
      '${two(here.day)}T${two(here.hour)}:${two(here.minute)}:'
      '${two(here.second)}$fraction$zone';
}
