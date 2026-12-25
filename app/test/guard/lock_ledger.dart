import 'dart:convert';

import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:test/test.dart';

import 'golden.dart';

/// The ledger file Python wrote, as it would have written it in this
/// computer's time zone.
///
/// `created_at` holds the local offset and is signed, so those two change with
/// the zone. Where the goldens are made nothing changes: the test then
/// compares Python's own bytes. Every row must carry a good signature.
String ledgerHere(String text) {
  final file = jsonDecode(text) as Map<String, dynamic>;
  return indentedJson({
    ...file,
    'entries': [for (final row in file['entries'] as List) _here(row).toJson()],
  });
}

LedgerEntry _here(Object? row) {
  final entry = LedgerEntry.fromJson(row)!;
  expect(entry.check(goldenKey).verified, isTrue, reason: entry.id);
  return LedgerEntry(
    id: entry.id,
    kind: entry.kind,
    day: entry.day,
    createdAt: isoLocal(DateTime.parse(entry.createdAt)),
    amount: entry.amount,
    device: entry.device,
    detail: entry.detail,
  ).sign(goldenKey);
}
