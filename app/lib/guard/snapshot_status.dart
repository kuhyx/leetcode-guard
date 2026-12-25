/// The snapshot's `status` block (`_snapshot_status.py`).
///
/// A sentence that explains a rule is written here, where the rule is, and
/// sent as text, so that the app never works a rule out by itself.
library;

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/projection.dart';
import 'package:leetcode_guard/guard/status_extra.dart';
import 'package:leetcode_guard/guard/status_full.dart';
import 'package:leetcode_guard/guard/status_unit.dart';

/// The caption of the credits.
String pricingNote() {
  final before = repriceDate.plus(-1);
  return '${pricingFor(repriceDate).describe()}, plus 1 on Mon/Fri/Sat/Sun '
      'while any debt is outstanding (before ${formatTarget(repriceDate)}: '
      '${pricingFor(before).describe()}). A missed day is owed at its price. '
      'Credits never expire and are not capped.';
}

Map<String, Object?> _verdictAndCredits(FullStatus full) {
  final gate = full.gate;
  final verdict = gate.verdict;
  final balance = gate.balance;
  final debt = gate.debt;
  return {
    'day': gate.day,
    'weekday': gate.weekday,
    'state': verdict.state,
    'locked': verdict.locked,
    'reason': verdict.reason,
    'explanation': explainNotTriggered(full),
    'cost': gate.cost,
    'surcharge': gate.surcharge,
    'credits': balance.credits,
    'charged': balance.charged,
    'available': balance.available,
    'needed': verdict.needed,
    'charged_today': verdict.chargedToday,
    'earned_all_time': full.ledger.earned,
    'spent_all_time': full.ledger.spent,
    'debt': {
      'owed': debt.owed,
      'repaid': debt.repaid,
      'outstanding': debt.outstanding,
      'missed_days': debt.missedDays,
      'summary': debt.summary,
    },
    'pricing_note': pricingNote(),
  };
}

Map<String, Object?> _solvesAndDays(FullStatus full) {
  final ledger = full.ledger;
  return {
    'solves': {
      'today': ledger.solvesToday,
      'last_7_days': ledger.solvesThisWeek,
      'total_credited': ledger.earned,
      'recent': [
        for (final solve in ledger.recentSolves)
          {'day': solve.day, 'title_slug': solve.slug, 'lang': solve.lang},
      ],
    },
    'days': {
      'charged': ledger.chargedDays,
      'start_date': full.setup.startDate,
      'in_force': full.setup.inForce,
    },
  };
}

Map<String, Object?> _budget(BudgetStatus budget) => {
  'label': budget.label,
  'used_7': budget.week,
  'used_30': budget.month,
  'used_90': budget.quarter,
  'limit_7': budget.policy.perWeek,
  'limit_30': budget.policy.perMonth,
  'limit_90': budget.policy.perQuarter,
  'exhausted': budget.exhausted,
  'next_wait_seconds': budget.nextWaitSeconds,
  'summary': budget.summary,
};

Map<String, Object?> _cache(CacheStatus cache) => {
  'name': cache.name,
  'exists': cache.exists,
  'entries': cache.entries,
  'age_days': cache.roundedAgeDays,
  'summary': cache.summary,
};

Map<String, Object?> _health(FullStatus full) {
  final gate = full.gate;
  final balance = gate.balance;
  return {
    'integrity': {
      'ok': balance.integrityOk,
      'tampered': balance.tampered,
      'discounted': balance.discounted,
      'unparsable': balance.unparsable,
      'clock_trusted': gate.clockTrusted,
      'total_entries': full.ledger.entries,
      'bootstrapped': full.ledger.bootstrapped,
      'ledger_path': full.setup.ledgerPath,
    },
    'environment': {
      'clock_trusted': gate.clockTrusted,
      'auth_present': gate.pool.authPresent,
      'auth_note': gate.pool.authNote,
      'pool_source': gate.pool.source,
      'pool_notes': gate.pool.notes,
      'cookies_configured': full.setup.cookiesConfigured,
      'sync_configured': full.setup.syncConfigured,
      'timer': {
        'enabled': full.timer.enabled,
        'next_fire': full.timer.nextFire,
        'detail': full.timer.detail,
      },
      'pool_cache': _cache(full.poolCache),
      'statement_cache': _cache(full.statementCache),
    },
  };
}

/// The whole block; the solved counts have keys of their own beside it.
Map<String, Object?> statusSection(FullStatus full) => {
  ..._verdictAndCredits(full),
  ..._solvesAndDays(full),
  'budgets': {
    'escape': _budget(full.escape),
    'incidents': _budget(full.incidents),
  },
  ..._health(full),
  'unit': unitMap(full.gate.unit),
  // The lock's own rows; `suggestions` is the plain list, for older apps.
  'lock': full.lock,
  'suggestions': [
    for (final item in full.gate.pool.suggestions)
      {
        'title': item.title,
        'difficulty': item.difficulty,
        'ac_rate': item.acRate,
        'url': item.url,
        'delayed_check': item.delayedCheck,
      },
  ],
};
