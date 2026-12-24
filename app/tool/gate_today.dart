/// Prints what the Dart rules say of the real files on each day given, one
/// JSON line per day. Writes nothing; `scripts/dart_parity.py --live` holds
/// it against what Python says. The ledger is taken as it stood that morning:
/// with today's, the clock rule would answer for every past day.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate_today.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

void main(List<String> days) {
  final files = GuardFiles.real();
  final key = HmacKey.read();
  final all = Ledger.load(files.ledger, key);
  for (final day in days) {
    final ledger = Ledger(keyReadable: all.keyReadable)
      ..append(
        all.entries.values.where(
          (entry) =>
              entry.day.compareTo(day) < (entry.kind == Kind.charge ? 0 : 1),
        ),
      );
    final verdict = decideToday(
      ledger,
      day: Day.parse(day)!,
      now: DateTime.now(),
      key: key,
      files: files,
    );
    final debt = verdict.debt;
    stdout.writeln(
      jsonEncode([
        day,
        verdict.state.label,
        verdict.cost,
        verdict.needed,
        verdict.reason,
        verdict.balance.credits,
        verdict.balance.charged,
        verdict.balance.solves,
        debt.owed,
        debt.repaid,
        debt.missedDays,
        all.tampered,
      ]),
    );
  }
}
