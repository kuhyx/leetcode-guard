/// The part of the delayed checks that needs no tutor read
/// (`_delayed_view.py`).
///
/// A delayed check was solved before it was offered, so "solved problems are
/// dropped" would hide it. It stays until a solve at or after its offer.
/// Only changes what is shown.
library;

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';

/// One signed credit: the accepted submission and when it was submitted, in
/// unix seconds.
typedef Credit = ({String id, double at});

const _creditPrefix = 'ac:';

/// Every verified `ac:<id>` credit by slug, earliest first.
Map<String, List<Credit>> ledgerCredits(Ledger ledger) {
  final found = <String, List<(int, Credit)>>{};
  var index = 0;
  for (final entry in ledger.entries.values) {
    final slug = entry.detail['title_slug'];
    if (entry.kind != Kind.credit ||
        !entry.verified ||
        !entry.id.startsWith(_creditPrefix) ||
        slug == null ||
        slug.isEmpty) {
      continue;
    }
    final at = double.tryParse(entry.detail['submitted_at'] ?? '');
    if (at == null) {
      guardLog(
        'ledger credit ${entry.id} has an unreadable submitted_at, ignored',
      );
      continue;
    }
    final id = entry.id.substring(_creditPrefix.length);
    found.putIfAbsent(slug, () => []).add((index++, (id: id, at: at)));
  }
  return {
    for (final MapEntry(key: slug, value: rows) in found.entries)
      slug: [for (final (_, credit) in rows..sort(_earliest)) credit],
  };
}

int _earliest((int, Credit) one, (int, Credit) other) {
  final byTime = one.$2.at.compareTo(other.$2.at);
  return byTime != 0 ? byTime : one.$1.compareTo(other.$1);
}

/// [solved] without the delayed checks still open.
///
/// [delayed] is the slug and offer time of each offered check, [solves] the
/// slug and submission time of each solve with a known time.
Set<String> viewSolved(
  Set<String> solved,
  Iterable<(String, double)> delayed,
  Iterable<(String, double)> solves,
) {
  final pairs = solves.toList();
  final hidden = {
    for (final (slug, offeredAt) in delayed)
      if (solved.contains(slug) &&
          !pairs.any((solve) => solve.$1 == slug && solve.$2 >= offeredAt))
        slug,
  };
  return hidden.isEmpty ? solved : solved.difference(hidden);
}
