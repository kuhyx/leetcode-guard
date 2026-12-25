/// Which entries count, and what is left to spend (`_balance.py`).
///
/// The balance is worked out from the entries each time; a stored total would
/// be one number to edit. The rule is lopsided on purpose:
///
/// - a credit counts only when the ledger trusts it, or writing
///   `{"kind": "credit"}` into the file would buy a day;
/// - a charge always counts, or spoiling its signature would refund a day.
library;

import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';

/// The slug a credit is priced by; null when it is worth its stated amount.
String? _pricedSlug(LedgerEntry entry, Map<String, String>? levels) {
  final slug = entry.detail['title_slug'] ?? '';
  final priced =
      levels != null &&
      slug.isNotEmpty &&
      entry.detail['source'] == Source.leetcode;
  return priced ? slug : null;
}

/// What one credit is worth: its amount, times the difficulty in [levels] for
/// a LeetCode solve. A problem not listed there counts as Easy.
int creditValue(LedgerEntry entry, Map<String, String>? levels) {
  final slug = _pricedSlug(entry, levels);
  if (slug == null) return entry.amount;
  return entry.amount * (difficultyWeights[levels![slug]] ?? 1);
}

/// What was earned and spent, in credits.
class Balance {
  /// A balance as counted by [Balance.of].
  const new({
    required this.credits,
    required this.charged,
    required this.discounted,
    required this.solves,
    this.integrityOk = true,
  });

  /// Counts [ledger]. [levels] prices each LeetCode solve by its problem's
  /// difficulty; without it every credit is worth the amount it states.
  factory of(Ledger ledger, [Map<String, String>? levels]) {
    var credits = 0;
    var charged = 0;
    var discounted = 0;
    final solves = {for (final level in difficultyWeights.keys) level: 0};
    solves[unknown] = 0;
    final unpriced = <String>{};
    for (final entry in ledger.entries.values) {
      if (entry.kind == Kind.charge) charged += entry.amount;
      if (entry.kind != Kind.credit) continue;
      if (!ledger.trusts(entry)) {
        discounted += entry.amount;
        continue;
      }
      credits += creditValue(entry, levels);
      final slug = _pricedSlug(entry, levels);
      if (slug == null) continue;
      final level = levels![slug];
      if (level == null) unpriced.add(slug);
      solves.update(level ?? unknown, (count) => count + 1);
    }
    if (unpriced.isNotEmpty) {
      guardLog(
        '${unpriced.length} solved problem(s) have no trusted difficulty row '
        'and count as Easy (1 credit): run `python3 -m leetcode_guard '
        '--backfill-difficulty`',
      );
    }
    if (discounted > 0) {
      guardLog(
        '$discounted ledger credits were refused (forged signature, or '
        'written by another device while the HMAC key is unreadable)',
      );
    }
    return Balance(
      credits: credits,
      charged: charged,
      discounted: discounted,
      solves: solves,
      integrityOk: ledger.keyReadable,
    );
  }

  /// The [solves] key of a problem whose difficulty is not known.
  static const unknown = 'unknown';

  /// Credits that count.
  final int credits;

  /// What the days took.
  final int charged;

  /// Credits in the file that were refused; the lock shows them.
  final int discounted;

  /// Solves by difficulty; for display.
  final Map<String, int> solves;

  /// False when the key was unreadable, so no signature was checked.
  final bool integrityOk;

  /// What is left. Below zero after a day settled without credits (the escape
  /// hatch): it carries on, and the next day costs its full price.
  int get available => credits - charged;
}
