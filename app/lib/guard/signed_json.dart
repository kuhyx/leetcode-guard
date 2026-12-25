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
String canonicalJson(Object? value) =>
    const _PythonJson(item: ',', colon: ':', sorted: true).write(value);

/// [value] as `json.dumps(value)`: how the small state files are written.
String plainJson(Object? value) => const _PythonJson(item: ', ').write(value);

/// [value] as `json.dumps(value, indent=2)`: how the ledger is written. The
/// history files use an [indent] of one space.
String indentedJson(Object? value, {String indent = '  '}) =>
    _PythonJson(item: ',', indent: indent).write(value);

/// Python's JSON text, to the byte: a signature is over the text.
class _PythonJson {
  const new({
    required this.item,
    this.colon = ': ',
    this.sorted = false,
    this.indent,
  });

  final String item;
  final String colon;
  final bool sorted;
  final String? indent;

  String write(Object? value) {
    final out = StringBuffer();
    _write(out, value, 0);
    return out.toString();
  }

  void _write(StringBuffer out, Object? value, int depth) {
    switch (value) {
      case final Map<String, Object?> map:
        final keys = sorted ? (map.keys.toList()..sort()) : map.keys;
        _group(out, '{}', keys, depth, (key) {
          _text(out, key);
          out.write(colon);
          _write(out, map[key], depth + 1);
        });
      case final List<Object?> list:
        _group(out, '[]', list, depth, (one) => _write(out, one, depth + 1));
      case final String text:
        _text(out, text);
      case final double number:
        out.write(pythonFloat(number));
      default:
        out.write(jsonEncode(value));
    }
  }

  void _group<T>(
    StringBuffer out,
    String brackets,
    Iterable<T> parts,
    int depth,
    void Function(T part) writePart,
  ) {
    if (parts.isEmpty) return out.write(brackets);
    final line = indent == null ? '' : '\n${indent! * depth}';
    final inner = indent == null ? '' : '$line$indent';
    out.write(brackets[0]);
    var first = true;
    for (final part in parts) {
      if (!first) out.write(item);
      first = false;
      out.write(inner);
      writePart(part);
    }
    out
      ..write(line)
      ..write(brackets[1]);
  }

  /// Printable ASCII without the two signs JSON escapes: nearly every text.
  static final _plain = RegExp(r'^[ !#-\[\]-~]*$');
  static final _escaped = RegExp('[^ -~]');

  /// Python escapes all but printable ASCII.
  static void _text(StringBuffer out, String text) => out.write(
    _plain.hasMatch(text)
        ? '"$text"'
        : jsonEncode(text).replaceAllMapped(
            _escaped,
            (m) =>
                '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
          ),
  );
}

/// [number] as Python's `repr` writes it: the digits are the ones Dart finds,
/// but Python turns to an exponent earlier, from 1e16 and below 0.0001.
String pythonFloat(double number) {
  // `Infinity`, `-Infinity` and `NaN`, spelt as Python's `json` spells them.
  if (!number.isFinite) return '$number';
  final size = number.abs();
  if (size == 0 || (size >= 1e-4 && size < 1e16)) return '$number';
  final [digits, power] = number.toStringAsExponential().split('e');
  return '${digits}e${power[0]}${power.substring(1).padLeft(2, '0')}';
}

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
