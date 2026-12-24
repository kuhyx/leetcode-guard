/// What a solve is worth: Easy 1, Medium 2, Hard 4 (`_difficulty.py`).
///
/// The ledger's rows all say `amount: 1`; the weight is looked up each time,
/// so a new price list never rewrites a signed row. The list itself is signed
/// too (`difficulty.json`): an editable one would turn every Easy into 4.
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Credits per accepted solve, by LeetCode's word for its difficulty.
const difficultyWeights = {'Easy': 1, 'Medium': 2, 'Hard': 4};

const _kind = 'difficulty';

/// A signed fact: LeetCode calls the problem [slug] [level]; [source] says
/// where that was read.
LedgerEntry difficultyRow(
  String slug,
  String level, {
  required DateTime now,
  required HmacKey? key,
  String source = 'pool',
}) => LedgerEntry(
  id: '$_kind:$slug',
  kind: _kind,
  day: Day.local(now).key,
  createdAt: isoLocal(now),
  amount: 0,
  detail: {'title_slug': slug, 'difficulty': level, 'source': source},
).sign(key);

/// The difficulty of each problem in [rows] (the signed list). A forged row,
/// or one with a word not known here, is left out: that solve is worth 1.
Map<String, String> trustedLevels(Ledger rows) => {
  for (final row in rows.ofKind(_kind))
    if (rows.trusts(row))
      if (row.detail case {'title_slug': final slug, 'difficulty': final level}
          when slug.isNotEmpty && difficultyWeights.containsKey(level))
        slug: level,
};

/// Every problem [ledger] holds a credit for, sorted.
List<String> creditedSlugs(Ledger ledger) => {
  for (final entry in ledger.ofKind(Kind.credit))
    if (entry.detail['title_slug'] case final slug? when slug.isNotEmpty) slug,
}.toList()..sort();
