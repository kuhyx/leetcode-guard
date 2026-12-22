/// Turns the visitor's ledger into the snapshot the real cards read.
library;

import 'package:leetcode_guard/site/rules.dart';

/// The snapshot JSON for [ledger] as of [now]. Sections a browser cannot
/// know (problem totals, acceptance, the PC's environment) are left out.
Map<String, Object?> siteSnapshot(Ledger ledger, DateTime now) {
  final today = dayOf(now);
  final key = dayKey(today);
  final paid = ledger.charges.containsKey(key);
  final price = ledger.cost(today);
  final need = paid || ledger.available >= price ? 0 : price - ledger.available;
  final debt = ledger.debt(today);
  final weekAgo = dayKey(today.subtract(const Duration(days: 6)));
  final perLevel = {
    for (final level in kWeights.keys)
      level: ledger.solves.where((s) => s.level == level).length,
  };
  final calendar = <String, int>{};
  for (final s in ledger.solves) {
    calendar[s.day] = (calendar[s.day] ?? 0) + 1;
  }
  final streaks = streaksOf(calendar.keys, today);
  final stamp = now.toUtc().toIso8601String();
  return {
    'schema': 1,
    'generated_at': stamp,
    'status': {
      'day': key,
      'state': paid ? 'already-charged' : 'locked',
      'locked': !paid,
      'reason': paid
          ? 'today is paid'
          : 'today costs $price, you have ${ledger.available}',
      'explanation': [
        'Easy earns 1 credit, Medium 2, Hard 4.',
        'Tue-Thu cost 2, Mon and Fri 3, Sat and Sun 4.',
        'A day left unpaid becomes debt.',
        'With debt, Fri to Mon cost 1 more, and that 1 repays it.',
      ],
      'cost': price,
      'surcharge': ledger.surcharge(today),
      'available': ledger.available,
      'needed': need,
      'charged_today': paid,
      'earned_all_time': ledger.earned,
      'spent_all_time': ledger.spent,
      'debt': {
        'owed': debt.owed,
        'repaid': debt.repaid,
        'outstanding': debt.outstanding,
        'missed_days': debt.missedDays,
      },
      'solves': {
        'today': calendar[key] ?? 0,
        'last_7_days': ledger.solves
            .where((s) => s.day.compareTo(weekAgo) >= 0)
            .length,
        'total_credited': ledger.solves.length,
        'recent': [
          for (final s in ledger.solves.reversed.take(30))
            {'day': s.day, 'title_slug': s.title, 'lang': s.lang},
        ],
      },
      'days': {
        'charged': ledger.charges.keys.toList()..sort(),
        'start_date': ledger.start,
        'in_force': true,
      },
    },
    'progress': {'solved': perLevel, 'solved_all': ledger.solves.length},
    'projection_price': kBasePrice,
    'projections': {
      for (final target in projectionTargets(today))
        dayKey(target): _projection(
          projectionTo(ledger, today, target),
          perLevel,
        ),
    },
    'profile': {
      'difficulty': {
        for (final MapEntry(:key, :value) in perLevel.entries)
          key.toLowerCase(): [value, null],
      },
      'streak_current': streaks.current,
      'streak_longest': streaks.longest,
      'calendar': calendar,
      'fetched_at': stamp,
    },
  };
}

/// Adds the solve counts after `required` new credits, all of them Easy: the
/// PC serves Easy problems first, and no total here limits how many.
Map<String, Object?> _projection(
  Map<String, Object?> projection,
  Map<String, int> solved,
) => {
  ...projection,
  'projected': {
    ...solved,
    'Easy': solved['Easy']! + (projection['required']! as int),
  },
};

/// Current and longest run of consecutive solving days. A run that reached
/// yesterday is still current: today is not over.
({int current, int longest}) streaksOf(Iterable<String> days, DateTime today) {
  final sorted = days.map(parseDay).toList()..sort();
  var run = 0;
  var longest = 0;
  DateTime? last;
  for (final day in sorted) {
    run = last != null && day.difference(last).inDays == 1 ? run + 1 : 1;
    if (run > longest) longest = run;
    last = day;
  }
  final alive = last != null && today.difference(last).inDays <= 1;
  return (current: alive ? run : 0, longest: longest);
}
