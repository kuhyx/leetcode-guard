/// What goes into the sync and what comes back (`_sync_records.py`,
/// `_sync_merge.py`, `_sync_token.py`).
///
/// One record per ledger entry, so a merge can only add rows. A row of another
/// PC is signed again with this PC's key, because each PC has its own.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

const _field = 'entry';

// What Python's `str.strip` and `str.splitlines` take as blank and line end.
const _blank =
    r'[\t-\r\x1c- \x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]';
final _edges = RegExp('^$_blank+|$_blank+\$');
final _lineEnd = RegExp(r'[\n-\r\x1c-\x1e\x85\u2028\u2029]');

/// Python's `str.strip`, which keeps a byte order mark.
String pythonStrip(String text) => text.replaceAll(_edges, '');

/// The text of [path] as Python reads it; throws on bytes that are no UTF-8.
String readText(String path) {
  final bytes = File(path).readAsBytesSync();
  final text = utf8.decode(bytes);
  // Dart's decoder swallows a byte order mark and Python's does not.
  final marked = bytes.length > 2 && bytes[0] == 0xef && bytes[1] == 0xbb;
  return marked && bytes[2] == 0xbf ? '\ufeff$text' : text;
}

/// The GitHub token at [path], or null when there is no usable one.
///
/// Log lines name the path, never what is in it.
String? readSyncToken(String path) {
  if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
    return null;
  }
  final String text;
  try {
    text = pythonStrip(readText(path));
  } on FileSystemException catch (error) {
    guardLog('cannot read the sync token at $path: ${error.message}');
    return null;
  }
  if (text.isEmpty) {
    guardLog('the sync token at $path is empty -- sync is disabled');
    return null;
  }
  return pythonStrip(text.split(_lineEnd).first);
}

final _isoTime = RegExp(
  r'^(\d{4})-(\d\d)-(\d\d)(?:.(\d\d)(?::(\d\d)(?::(\d\d)(?:[.,](\d+))?)?)?'
  r'(Z|[+-]\d\d(?::?\d\d(?::?\d\d)?)?)?)?$',
);

/// [text] as `datetime.fromisoformat` reads it (extended format only); null
/// when it is no time. A time without an offset is local.
DateTime? parseIso(String text) {
  final match = _isoTime.firstMatch(text);
  if (match == null) return null;
  int part(int group) => int.parse(match[group] ?? '0');
  final micros = int.parse((match[7] ?? '').padRight(6, '0').substring(0, 6));
  final utc = DateTime.utc(
    part(1),
    part(2),
    part(3),
    part(4),
    part(5),
    part(6),
    micros ~/ 1000,
    micros % 1000,
  );
  // DateTime.utc rolls 30 February over; Python refuses it.
  final exact =
      part(1) > 0 &&
      utc.month == part(2) &&
      utc.day == part(3) &&
      part(4) < 24 &&
      part(5) < 60 &&
      part(6) < 60;
  if (!exact) return null;
  final zone = match[8];
  if (zone == null) {
    return DateTime(
      part(1),
      part(2),
      part(3),
      part(4),
      part(5),
      part(6),
      micros ~/ 1000,
      micros % 1000,
    );
  }
  if (zone == 'Z') return utc;
  final digits = zone.substring(1).replaceAll(':', '').padRight(6, '0');
  final offset = Duration(
    hours: int.parse(digits.substring(0, 2)),
    minutes: int.parse(digits.substring(2, 4)),
    seconds: int.parse(digits.substring(4, 6)),
  );
  return utc.add(zone.startsWith('-') ? offset : -offset);
}

// The stamp comes from the entry, so an unchanged ledger is the same bytes.
// A `seen` marker sits at the epoch: another PC's credit of that id must win.
Hlc _stamp(LedgerEntry entry) {
  var millis = 0;
  if (entry.kind != Kind.seen) {
    final moment = parseIso(entry.createdAt);
    if (moment == null) {
      guardLog(
        'ledger entry ${entry.id} has an unparsable created_at '
        '"${entry.createdAt}" -- stamping it at the epoch',
      );
    } else {
      millis = (moment.microsecondsSinceEpoch / 1000000 * 1000).toInt();
    }
  }
  return Hlc(
    wallTimeMs: millis,
    counter: 0,
    nodeId: entry.device.isEmpty ? deviceId : entry.device,
  );
}

/// The ledger as records, one per entry, without signatures.
Log recordsFromLedger(Ledger ledger) => {
  for (final MapEntry(key: id, value: entry) in ledger.entries.entries)
    id: Record(
      id: id,
      fields: {_field: (entry.toJson()..remove('hmac'), _stamp(entry))},
    ),
};

/// The entries of merged records; deleted and unreadable ones are left out.
List<LedgerEntry> entriesFromRecords(Log log) {
  final entries = <LedgerEntry>[];
  for (final record in log.values) {
    if (record.deleted) continue;
    final field = record.fields[_field];
    if (field == null) {
      guardLog('sync record ${record.id} has no $_field field');
      continue;
    }
    final entry = LedgerEntry.fromJson(field.$1);
    if (entry == null) {
      guardLog('sync record ${record.id} does not parse as a ledger entry');
    } else {
      entries.add(entry);
    }
  }
  return entries;
}

/// The text of a device file, byte for byte as Python writes it.
String encodeLog(Log log) => plainJson({
  for (final MapEntry(:key, :value) in log.entries) key: value.toJson(),
});

/// Reads a device file.
///
/// Throws [FormatException] for a file Python skips, and [StateError] for one
/// that makes Python's whole sync fail.
Log decodeLog(String text) {
  final raw = jsonDecode(text);
  if (raw is! Map<String, Object?>) {
    throw const FormatException('expected a JSON object of records');
  }
  return {
    for (final MapEntry(:key, :value) in raw.entries) key: _record(value),
  };
}

Record _record(Object? data) {
  if (data case {'fields': final Object? fields}) {
    if (fields is! Map<String, Object?>) {
      throw StateError('record fields are no object');
    }
    final read = {
      for (final MapEntry(:key, :value) in fields.entries) key: _pair(value),
    };
    final deletedHlc = data['deleted_hlc'];
    final gone = deletedHlc == null ? null : _hlc(deletedHlc);
    if (data case {'id': final String id, 'deleted': final Object? deleted}) {
      return Record(
        id: id,
        fields: read,
        deleted: _truthy(deleted),
        deletedHlc: gone,
      );
    }
  }
  throw const FormatException('not a record');
}

Field _pair(Object? pair) {
  if (pair case [final Object? value, final Object? stamp]) {
    return (value, _hlc(stamp));
  }
  throw const FormatException('not a [value, clock] pair');
}

final _clock = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z-');

Hlc _hlc(Object? text) {
  if (text is! String) throw StateError('a clock stamp is no text');
  if (!_clock.hasMatch(text)) throw FormatException('not a clock', text);
  final hlc = Hlc.fromStr(text);
  // Hlc.fromStr rolls an impossible date over.
  if (!hlc.toStr().startsWith(text.substring(0, 24))) {
    throw FormatException('not a clock', text);
  }
  return hlc;
}

bool _truthy(Object? value) => switch (value) {
  null || false || 0 || '' => false,
  List(isEmpty: true) || Map(isEmpty: true) => false,
  _ => true,
};

/// The rows this PC may publish: the ones its own key verifies.
Ledger pushable(Ledger ledger) =>
    Ledger(keyReadable: ledger.keyReadable)
      ..entries.addAll({
        for (final MapEntry(:key, :value) in ledger.entries.entries)
          if (value.verified) key: value,
      });

/// Puts the [merged] rows the ledger lacks into it, signed with [key], and
/// lets a credit replace a `seen` marker; says how many went in.
int take(Ledger ledger, Iterable<LedgerEntry> merged, HmacKey? key) {
  var taken = 0;
  for (final entry in merged) {
    final mine = ledger.entries[entry.id];
    final wanted =
        mine == null || (mine.kind == Kind.seen && entry.kind == Kind.credit);
    if (!wanted) continue;
    ledger.entries[entry.id] = entry.sign(key);
    taken++;
  }
  return taken;
}
