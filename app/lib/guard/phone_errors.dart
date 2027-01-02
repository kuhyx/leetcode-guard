/// The status app's errors as the phone reports them: parsed, mirrored and
/// shown.
///
/// For display only: the phone can write this, so it proves nothing.
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// How far back the status looks.
const recentPhoneErrors = Duration(days: 7);

/// Where the errors and the keys already notified about are kept.
String phoneErrorsFile(GuardFiles files) => files.data('phone_errors.json');

// Python's white space, which is not quite Dart's `\s`.
const _narrow = r'\t-\r\x1c- \x85\xa0';
const _wide = r'\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000';
const _space = '$_narrow$_wide';

// Addresses, query strings and named secrets. The look-behind is Python's
// `\b`, which knows letters beyond ASCII.
final _secrets = RegExp(
  '[a-z][a-z0-9+.-]*://[^$_space]+|\\?[^$_space]*|'
  '(?<![\\p{L}\\p{N}_])(?:auth|key|token)=[^$_space]*',
  caseSensitive: false,
  unicode: true,
);

/// One distinct error one install showed.
class PhoneError {
  /// An error of [device].
  const new({
    required this.device,
    required this.message,
    required this.firstSeen,
    required this.lastSeen,
    required this.count,
  });

  /// The install.
  final String device;

  /// What it said, with secrets cut out.
  final String message;

  /// When it was first seen, as the phone wrote it.
  final String firstSeen;

  /// When it was last seen, as the phone wrote it.
  final String lastSeen;

  /// How often: an int, or a bool, which Python takes for a number too.
  final Object count;

  /// What a notification is deduplicated by.
  String get key => '$device|$firstSeen';

  Json get _json => {
    'device': device,
    'message': message,
    'first_seen': firstSeen,
    'last_seen': lastSeen,
    'count': count,
  };
}

// Python's `str` of a JSON value.
String _text(Object? value) => switch (value) {
  null => 'None',
  true => 'True',
  false => 'False',
  final String text => text,
  final double number => pythonFloat(number),
  _ => plainJson(value),
};

PhoneError? _entry(String device, Object? raw) {
  if (raw case {'message': final String message, 'count': final Object count}
      when count is int || count is bool) {
    return PhoneError(
      device: device,
      message: message.replaceAll(_secrets, '...'),
      firstSeen: _text(raw['first_seen']),
      lastSeen: _text(raw['last_seen']),
      count: count,
    );
  }
  return null;
}

// A device's value: a JSON string, or an object taken as it is.
Object? _leaf(Object? raw) {
  if (raw is! String) return raw;
  try {
    return jsonDecode(raw);
  } on FormatException catch (error) {
    guardLog('phone error leaf is not JSON; skipped: $error');
    return null;
  }
}

/// Every well-formed error under `app_errors`; junk is skipped.
List<PhoneError> parsePhoneErrors(Object? raw) => [
  if (raw is Json)
    for (final MapEntry(key: device, :value) in raw.entries)
      if (_leaf(value) case {'errors': final List<Object?> listed})
        for (final item in listed) ?_entry(device, item),
];

PhoneError? _mirrored(Object? raw) => switch (raw) {
  {
    'device': final String device,
    'message': final String message,
    'first_seen': final String firstSeen,
    'last_seen': final String lastSeen,
    'count': final Object count,
  }
      when (count is int || count is bool) && raw.length == 5 =>
    PhoneError(
      device: device,
      message: message,
      firstSeen: firstSeen,
      lastSeen: lastSeen,
      count: count,
    ),
  _ => null,
};

/// The mirrored errors and the notified keys in [path]; empty when it is
/// missing or unreadable.
(List<PhoneError>, Set<String>) readPhoneMirror(String path) {
  final doc = readJsonObject(path);
  if (doc case {
    'errors': final List<Object?> listed,
    'notified': final List<Object?> notified,
  }) {
    final errors = [for (final item in listed) ?_mirrored(item)];
    if (errors.length == listed.length) {
      return (errors, {for (final key in notified) _text(key)});
    }
  }
  if (doc != null) guardLog('phone error mirror $path unreadable');
  return ([], {});
}

/// Replaces the mirror in [path]; false when it cannot be written.
bool writePhoneMirror(
  String path,
  List<PhoneError> errors,
  Set<String> notified,
) {
  final doc = {
    'errors': [for (final error in errors) error._json],
    'notified': notified.toList()..sort(),
  };
  try {
    writeAtomically(path, plainJson(doc));
  } on Exception catch (error) {
    guardLog('cannot write phone error mirror $path: $error');
    return false;
  }
  return true;
}

// The forms of `datetime.fromisoformat` that name their time zone.
final _moment = RegExp(
  r'^(\d{4})(-?)(\d\d)\2(\d\d).(\d\d)(?::?(\d\d)(?::?(\d\d)(?:[.,](\d+))?)?)?'
  r'(?:Z|([+-])(\d\d)(?::?(\d\d)(?::?(\d\d))?)?)$',
);

/// [text] as a moment; null when it cannot be read or has no time zone.
DateTime? _seen(String text, {String which = 'last'}) {
  final match = _moment.firstMatch(text);
  if (match != null) {
    int part(int group) => int.parse(match[group] ?? '0');
    final fraction = (match[8] ?? '').padRight(6, '0').substring(0, 6);
    final wall = DateTime.utc(
      part(1),
      part(3),
      part(4),
      part(5),
      part(6),
      part(7),
      0,
      int.parse(fraction),
    );
    final offset = Duration(
      hours: part(10),
      minutes: part(11),
      seconds: part(12),
    );
    // DateTime rolls a month 13 over instead of refusing it.
    if (wall.month == part(3) &&
        wall.day == part(4) &&
        wall.hour == part(5) &&
        wall.minute == part(6) &&
        wall.second == part(7) &&
        offset < const Duration(days: 1)) {
      return match[9] == '-' ? wall.add(offset) : wall.subtract(offset);
    }
  }
  guardLog('phone error has an unreadable $which-seen: $text');
  return null;
}

/// The status's phone section from the mirror in [path]; empty when nothing
/// was seen lately.
List<String> phoneErrorLines(String path, DateTime now) {
  final cutoff = now.subtract(recentPhoneErrors);
  final recent = [
    for (final (index, error) in readPhoneMirror(path).$1.indexed)
      if (_seen(error.lastSeen) case final seen? when !seen.isBefore(cutoff))
        (seen, index, error),
  ];
  if (recent.isEmpty) return [];
  recent.sort((a, b) {
    final newest = b.$1.compareTo(a.$1);
    return newest != 0 ? newest : a.$2 - b.$2;
  });
  return [
    'phone errors (seen in the last 7 days):',
    for (final (seen, _, error) in recent) _line(seen, error),
  ];
}

String _line(DateTime seen, PhoneError error) {
  final when = isoLocal(seen).substring(0, 16).replaceFirst('T', ' ');
  final device = String.fromCharCodes(error.device.runes.take(8));
  // The count runs from the first time on, not over the days of the heading.
  final first = switch (_seen(error.firstSeen, which: 'first')) {
    final first? => ' since ${isoLocal(first).substring(0, 10)}',
    null => '',
  };
  return '  $when  ${error.message}  x${_text(error.count)}$first  [$device]';
}
