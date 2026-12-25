/// The status snapshot as `--status` text and as flat data for the MCP
/// (`_status_format.py`). Nothing here reads a file or the clock.
library;

import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/status_model.dart';
import 'package:leetcode_guard/guard/status_unit.dart';

/// How the credits were priced; null when nothing was solved.
String? weightingLine(Map<String, int> solves) {
  if (solves.values.every((count) => count == 0)) return null;
  final unknown = solves['unknown'] ?? 0;
  final parts = [
    for (final MapEntry(key: name, value: weight) in difficultyWeights.entries)
      '$name x$weight: ${solves[name] ?? 0}',
    if (unknown != 0) 'no difficulty yet (counted Easy): $unknown',
  ];
  return 'priced     ${parts.join(', ')}';
}

/// The snapshot as plain data, with the keys and order the MCP tools return.
Map<String, Object?> snapshotMap(StatusSnapshot snapshot) {
  final StatusSnapshot(:debt, :verdict, :balance, :pool) = snapshot;
  return {
    'day': snapshot.day,
    'weekday': snapshot.weekday,
    'cost': snapshot.cost,
    'debt': {
      'owed': debt.owed,
      'repaid': debt.repaid,
      'missed_days': debt.missedDays,
    },
    'surcharge': snapshot.surcharge,
    'debt_owed': debt.owed,
    'debt_repaid': debt.repaid,
    'debt_outstanding': debt.outstanding,
    'missed_days': debt.missedDays,
    'credits': balance.credits,
    'charged': balance.charged,
    'available': balance.available,
    'needed': verdict.needed,
    'state': verdict.state,
    'locked': verdict.locked,
    'reason': verdict.reason,
    'charged_today': verdict.chargedToday,
    'integrity_ok': balance.integrityOk,
    'tampered': balance.tampered,
    'discounted': balance.discounted,
    'unparsable': balance.unparsable,
    'clock_trusted': snapshot.clockTrusted,
    'auth_present': pool.authPresent,
    'auth_note': pool.authNote,
    'pool_source': pool.source,
    'pool_notes': pool.notes,
    'suggestions': [
      for (final item in pool.suggestions)
        {
          'title': item.title,
          'difficulty': item.difficulty,
          'ac_rate': item.acRate,
          'url': item.url,
          'unit': item.unit,
          'theory': item.theory,
          'delayed_check': item.delayedCheck,
        },
    ],
    'solves': {...balance.solves},
  };
}

/// [number] with one decimal as Python writes it: an exact half (a quarter
/// past or before a whole number) goes to the even digit.
String _oneDecimal(double number) {
  if ((number * 4) % 2 != 1) return number.toStringAsFixed(1);
  return (double.parse(roundedEven(number * 10)) / 10).toStringAsFixed(1);
}

/// One numbered line of the list.
String _row(int number, Suggestion item) {
  final mark = item.delayedCheck ? '  ${Glyph.delayedCheck} delayed check' : '';
  return '  ${'$number'.padLeft(2)}. ${item.title} -- ${item.difficulty} - '
      '${_oneDecimal(item.acRate)}%$mark';
}

/// The snapshot for a terminal.
String formatStatus(StatusSnapshot snapshot) {
  final StatusSnapshot(:cost, :surcharge, :balance, :verdict, :pool) = snapshot;
  final costs = surcharge == 0
      ? 'costs $cost'
      : 'costs $cost (${cost - surcharge} +$surcharge debt)';
  final credits =
      'credits    ${balance.credits} earned - ${balance.charged} spent '
      '= ${balance.available} available';
  final needed =
      'needed     ${verdict.needed} more '
      'solve${verdict.needed == 1 ? '' : 's'} to unlock today';
  return [
    'day        ${snapshot.day} (${snapshot.weekday}), $costs',
    credits,
    ?weightingLine(balance.solves),
    'debt       ${snapshot.debt.summary}',
    'state      ${verdict.state} -- ${verdict.reason}',
    if (verdict.needed != 0) needed,
    if (!balance.integrityOk) 'integrity  OFF -- the HMAC key is unreadable',
    if (balance.tampered != 0)
      'tampered   ${balance.tampered} entries failed their signature',
    if (balance.discounted != 0)
      'refused    ${balance.discounted} credits were not counted',
    if (balance.unparsable != 0)
      'unreadable ${balance.unparsable} ledger rows could not be parsed',
    if (!snapshot.clockTrusted)
      'clock      UNTRUSTED -- the system date moved backwards',
    ...unitLines(snapshot.unit),
    'pool       ${pool.suggestions.length} suggestions from ${pool.source}',
    for (final note in pool.notes) '  note: $note',
    for (final (index, item) in pool.suggestions.indexed) _row(index + 1, item),
  ].join('\n');
}
