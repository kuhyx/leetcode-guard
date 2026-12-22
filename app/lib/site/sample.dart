/// An invented month of history, dated back from today.
library;

import 'package:leetcode_guard/site/rules.dart';

const _made = [
  ('Invented: count the lanterns', 'Easy'),
  ('Invented: merge two queues', 'Easy'),
  ('Invented: longest calm streak', 'Medium'),
  ('Invented: pair up the socks', 'Easy'),
  ('Invented: shortest ferry route', 'Medium'),
  ('Invented: rotate the shelf', 'Easy'),
  ('Invented: schedule the kilns', 'Hard'),
];

const _langs = ['python3', 'typescript', 'python3', 'cpp'];

/// Thirty days with three missed ones, one of them two days ago so debt is
/// left. Today is still unpaid and at most one credit is in hand, so the
/// visitor's first logged solve moves something.
Ledger sampleLedger(DateTime now) {
  final today = dayOf(now);
  DateTime ago(int n) => today.subtract(Duration(days: n));
  final ledger = Ledger(start: dayKey(ago(30)));
  var next = 0;
  for (var back = 30; back > 0; back--) {
    if (const {24, 9, 2}.contains(back)) continue;
    final day = ago(back);
    while (!ledger.settle(day)) {
      final (title, level) = _made[next % _made.length];
      ledger.solves.add(
        LoggedSolve(
          day: dayKey(day),
          title: title,
          level: level,
          lang: _langs[next % _langs.length],
        ),
      );
      next++;
    }
  }
  // Trim today's starting balance to at most one credit.
  final spare = ledger.available - 1;
  if (spare > 0) {
    final key = dayKey(ago(1));
    ledger.charges[key] = ledger.charges[key]! + spare;
  }
  return ledger;
}
