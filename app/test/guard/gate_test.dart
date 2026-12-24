import 'dart:io';

import 'package:leetcode_guard/guard/clock_guard.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/submission.dart';
import 'package:test/test.dart';

import 'golden.dart';

const solve = AcSubmission(
  id: '77',
  title: 'Two Sum',
  slug: 'two-sum',
  timestamp: 1766570400,
  lang: 'dart',
);
final monday = Day(2026, 12, 7);
final maker = EntryMaker(now: goldenNow, key: goldenKey);

/// One entry of a golden ledger: how Python built it.
LedgerEntry build(List<dynamic> row) {
  final [id, kind, day, amount, slug, source, device, how] = row;
  final entry = LedgerEntry(
    id: id as String,
    kind: kind as String,
    day: day as String,
    createdAt: '',
    amount: amount as int,
    device: device as String,
    detail: {'title_slug': slug as String, 'source': source as String},
  );
  return how == 'signed' ? entry.sign(goldenKey) : entry;
}

Map<String, Object?> answer(Map<String, dynamic> given) {
  bool Function(Day) among(String list) {
    final days = (given[list] as List).toSet();
    return (day) => days.contains(day.key);
  }

  final day = Day.parse(given['today'] as String)!;
  final readable = given['keyReadable'] as bool;
  final rows = (given['entries'] as List).cast<List<dynamic>>();
  final ledger = Ledger(keyReadable: readable)..append(rows.map(build));
  final debt = Debt.of(
    ledger,
    day: day,
    isFree: among('free'),
    isSick: among('sick'),
    start: monday,
  );
  final verdict = decide(
    ledger,
    day: day,
    now: goldenNow,
    key: readable ? goldenKey : null,
    context: DayContext(
      freeDay: among('free')(day),
      debt: debt,
      workdayPenalty: given['penalty'] as bool,
      sickDay: among('sick')(day),
      focusDay: given['focus'] as String?,
      levels: (given['levels'] as Map<String, dynamic>?)?.cast(),
    ),
  );
  final balance = verdict.balance;
  return {
    'state': verdict.state.label,
    'locked': verdict.state.locked,
    'cost': verdict.cost,
    'needed': verdict.needed,
    'reason': verdict.reason,
    'charge': verdict.charge?.toJson(),
    'balance': [balance.credits, balance.charged, balance.available],
    'discounted': balance.discounted,
    'solves': balance.solves,
    'debt': [debt.owed, debt.repaid, debt.missedDays, debt.outstanding],
    'debtLine': debt.line,
  };
}

void main() {
  test('says what Python says of 120 random ledgers', () {
    final log = catchLog();
    for (final (n, row) in golden('gate').indexed) {
      final given = row as Map<String, dynamic>;
      expect(answer(given), given['answer'], reason: 'case $n: $given');
    }
    for (final word in ['refused', 'as Easy', 'unparsable', 'earlier']) {
      expect(log, contains(contains(word)));
    }
  });

  test('makes every kind of entry as Python does', () {
    final made = [
      maker.credit(solve, monday),
      maker.seen(solve, monday),
      maker.bootstrap(monday, seeded: 20),
      maker.charge(monday, source: Source.escape),
      maker.charge(monday, surcharge: 1),
      maker.progress(monday, done: 1, target: 3),
      difficultyRow(
        'two-sum',
        'Easy',
        now: goldenNow,
        key: goldenKey,
        source: 'statement',
      ),
    ];
    expect([for (final entry in made) entry.toJson()], golden('entries'));
    expect(solve.title, 'Two Sum');
  });

  test('before the first day nothing is locked and nothing is owed', () {
    final day = Day(2026, 8, 3);
    final ledger = Ledger(keyReadable: true);
    final verdict = decide(ledger, day: day, now: goldenNow, key: goldenKey);
    expect(verdict.state, GateState.notStarted);
    expect(verdict.reason, 'the gate does not start until 2026-08-04');
    bool no(Day _) => false;
    expect(Debt.of(ledger, day: day, isFree: no, isSick: no).owed, 0);
    expect(clockFault(ledger, day), isNull);
  });

  test('a paid day is written once, and the next run finds it', () {
    final dir = Directory.systemTemp.createTempSync('gate');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/ledger.json';
    final tuesday = monday.plus(1);
    final ledger = Ledger(keyReadable: true)
      ..append([maker.credit(solve, monday)]);
    GateDecision ask(Ledger ledger) => decide(
      ledger,
      day: tuesday,
      now: goldenNow,
      key: goldenKey,
      context: const DayContext(levels: {'two-sum': 'Medium'}),
    );
    expect(ask(ledger).apply(ledger, path), isTrue);
    final again = Ledger.load(path, goldenKey);
    expect(ask(again).state, GateState.alreadyCharged);
    expect(ask(again).balance.available, 0);
    expect(ask(again).apply(again, path), isFalse);
  });

  test('only signed rows with a known word price a solve', () {
    LedgerEntry row(String slug, String level) =>
        difficultyRow(slug, level, now: goldenNow, key: goldenKey);
    final rows = Ledger(keyReadable: true)
      ..append([
        row('a', 'Hard'),
        row('b', 'Brutal'),
        row('', 'Easy'),
        row('c', 'Hard').sign(null),
        maker.credit(solve, monday),
      ]);
    expect(trustedLevels(rows), {'a': 'Hard'});
    expect(creditedSlugs(rows), ['two-sum']);
  });
}
