import 'dart:io';

import 'package:leetcode_guard/guard/balance.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/gate_progress.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

final Day _today = Day.local(DateTime(2026, 12, 24, 12));

GateDecision _decision(GateState state, int available, int needed) =>
    GateDecision(
      state: state,
      day: _today,
      cost: needed,
      balance: Balance(
        credits: available,
        charged: 0,
        discounted: 0,
        solves: const {},
      ),
      debt: Debt.none,
      reason: '',
      needed: needed,
    );

/// A ledger with a bug in it: reading its entries fails.
class _Broken extends Ledger {
  new() : super(keyReadable: true);

  @override
  Map<String, LedgerEntry> get entries => throw const FormatException('bug');
}

void main() {
  test('counts, shows and writes as Python does', () {
    catchLog();
    final offset = goldenNow.toLocal().timeZoneOffset.inMinutes;
    final rows = golden('gate_progress')
        .cast<Map<String, dynamic>>()
        .where((row) => row['offset'] == offset)
        .toList();
    expect(rows, isNotEmpty, reason: 'flutter_test_config.dart sets the zone');
    for (final row in rows) {
      final home = tempHome();
      final path = home.ledger;
      final keyPath = home.data('key');
      put(home.data('other'), '');
      if (row['key'] case final String secret) put(keyPath, secret);
      if (row['ledger'] case final String text) put(path, text);
      if (row['levels'] case final String text) put(home.difficulty, text);
      final key = HmacKey.read(keyPath);
      final decision = _decision(
        GateState.values.firstWhere((one) => one.label == row['state']),
        row['available'] as int,
        row['needed'] as int,
      );
      final ledger = Ledger.load(path, key);
      final levels = trustedLevels(Ledger.load(home.difficulty, key));
      final strip = stripCounts(ledger, decision, files: home, key: key);
      final folder = File(path).parent.path;
      final wrote = <bool>[];
      for (final blocked in [row['blocked'] as bool, false, false]) {
        final fresh = Ledger.load(path, key);
        if (blocked) Process.runSync('chmod', ['500', folder]);
        wrote.add(
          applyProgress(
            fresh,
            decision,
            path,
            now: goldenNow,
            files: home,
            key: key,
          ),
        );
        if (blocked) Process.runSync('chmod', ['700', folder]);
      }
      final file = File(path);
      expect(
        {
          'earned': earnedToday(ledger, day: _today, levels: levels),
          'plain': earnedToday(ledger, day: _today),
          'hollow': strip.hollow,
          'filled': strip.filled,
          'wrote': wrote,
          'file': file.existsSync() ? file.readAsStringSync() : null,
        },
        row['out'],
        reason: '$row',
      );
    }
  });

  test('a failure costs the row and the filled dots, never more', () {
    final log = catchLog();
    final home = tempHome();
    final decision = _decision(GateState.insufficient, 2, 3);
    final wrote = applyProgress(
      _Broken(),
      decision,
      home.ledger,
      now: goldenNow,
      files: home,
      key: goldenKey,
    );
    expect(wrote, isFalse);
    expect(File(home.ledger).existsSync(), isFalse);
    expect(stripCounts(_Broken(), decision, files: home, key: goldenKey), (
      hollow: 3,
      filled: null,
    ));
    expect(log, hasLength(2));
  });
}
