# Debt — missed days raise the daily quota by one until repaid

This doc names the old Python files.
The file `app/lib/guard/name.dart` now does the job of `_name.py`.

Design record for the rule added on 2026-09-11. Decided in a planning session
after an eight-day vacation (2026-09-03 → 09-10) that, under the old policy,
cost nothing.

## The rule

- Every past day from `DEBT_START_DATE` (= the gate start, 2026-08-04) that
  carries **no charge** and was **neither a declared free day nor a sick
  day** is *owed* at the
  price it would have cost on that date: from 2026-10-07, 2 on Tue-Thu, 3 on
  Mon/Fri and 4 on Sat/Sun; from 2026-09-21, 1 on Tue-Thu and 2 on
  Mon/Fri/Sat/Sun; before that, 1 on a weekday and 2 on Saturday or Sunday.
- While anything is outstanding, every gated **Mon/Fri/Sat/Sun** costs **one
  extra credit**; that credit is the repayment. Mon/Fri 3 → 4, Sat/Sun 4 → 5.
  Tue-Thu never carry it (`_daycost.surcharge_applies`), so a Tue-Thu solve
  repays nothing.
- Repayment is one per surcharged day. No cap on the debt, permanent rule.
- Free days pause the debt: no charge, no repayment.
- **Sick days** (`sickdays`, a pool of their own -- never called free) do the
  same: the gate stands down (`GateState.UNLOCKED_SICK_DAY`, `sick-day` in
  `--status`/MCP), nothing is charged, and the day adds nothing to `owed`.
  The undone work is not spread into the future. A wake-alarm
  `workday_penalty.json` is ignored on a sick day. A charge that exists anyway
  (settled before the day was marked, or by the escape hatch) is an ordinary
  charge: it is never owed, and it repays by the same rule as on any other
  day -- a `+1` surcharge on a sick Mon/Fri/Sat/Sun still counts, Tue-Thu
  never carries one. Solves on a sick day credit normally. An unreadable
  sick-day pool reads as "not sick" (`sickdays.stands_down` never raises), so
  the normal rules apply.
- **Focus projects** (`focus_project.stands_down("leetcode", day)`, wrapped
  in `_focus.stands_down`) count as a sick day that does not keep this gate:
  `_sick.leetcode_stands_down` is True, so no charge, no debt owed for that
  day (past days included), no lock, no workday penalty. If `focus_project`
  cannot be imported the error is logged and the gate applies as before.
  The verdict says `focus-day` (`focus day: <project name>`, `GateState.
  UNLOCKED_FOCUS_DAY`) and the day costs 0; a real sick day keeps `sick-day`.
- **A sick day can keep this gate** (`sickdays add --keep leetcode`, or
  `sickdays keep <day> leetcode`; sickdays 0.2.0). "Sick" above always means
  *leetcode stands down* (`_sick.leetcode_stands_down`): sick **and** not kept.
  A kept sick day is an ordinary day in every respect -- it locks, it is
  priced as usual, a workday penalty dated on it applies, and if it passes
  with no charge it is **owed**, past days included. The keep set can only be
  edited for today or later, so a past day's debt cannot be rewritten. A
  workday penalty is void only when the *missed ring* fell on a day the
  `alarm` switch stood down; keeping `alarm` keeps the penalty.
- An escape-hatch or outage settlement charges the *base* cost: that day is
  settled (not owed) but repays nothing.

On the day it shipped the live ledger owed **22 credits over 18 missed days**
(the 08-05..08-11 lockout-incident week, 08-13, 08-27 and the vacation).

## Why derived, never stored

`_debt.compute_debt` walks the calendar `[epoch, today)` against the set of
charged days and the free-day and sick-day pools, and sums `amount - day_cost(day)` over
charges as repayment. Nothing is written.

- `rm ledger.json` makes every day since the epoch uncharged and *grows* the
  debt. A stored `debt:` entry would have the opposite property — the same
  mistake as the reverted `charge:<today>` bookkeeping in the 2026-08-05
  incident.
- Back-filling `charge:<past-date>` for missed days is off the table: that is
  the exact key `decide` unlocks on, and it feeds `latest_charged_day` in the
  clock guard.
- The free-day and sick-day pools are consulted only for uncharged days, so the lookup cost
  scales with days actually missed, not with the calendar.

## Why repayment follows the credit rule

The HMAC covers `amount` and `detail`, but charges count even when their
signature fails (discarding one would be a refund). If repayment counted the
same way, appending `{"kind": "charge", "amount": 99}` unsigned would clear the
debt. So the surcharge component is read only from *trusted* charges (valid
signature, or this device's own entry when the key is unreadable — the same
rule credits use, `_balance.is_trusted`). An untrusted charge still counts as
spent in full: inflating one costs balance and buys nothing.

## The bug this uncovered

`apply_decision` had exactly one call site, inside the poll loop. The timer
path (`_cli._run_lock`) returned on any non-locked decision — including
`UNLOCKED_CHARGED_NOW` — without writing the charge. A day paid from banked
credit therefore left no charge behind, which under this rule would read as a
missed day. It had never bitten because the balance had been zero at every day
boundary since install (every charge in the live ledger shares a timestamp
with its credit). Fixed in its own commit, test first:
`test_production_persists_the_charge_when_banked_credit_pays_for_today`.

## Test plumbing

`tests/_debt_fixtures.py` (a pytest plugin, because `conftest.py` sits at the
250-line cap) moves `DEBT_START_DATE` to `date.max` in every module for every
test, so the suite defaults to zero debt. `debt_starts(MONDAY)` switches it on.
The demo passes `demo=True` to `decide_today` and shows no debt, because it
deletes its ledger every run.

## Credits are difficulty-weighted (2026-11-02)

Easy 1, Medium 2, Hard 4 credits per accepted submission, retroactive. Debt is
untouched in structure: it is still derived from charges and the calendar, and
repayment is still one per surcharged day -- only the *credit* side of the
balance changed, so a Medium solve covers a 2-credit day alone. Weights are read
from signed rows in `difficulty.json` (`_difficulty.py`), never stored in the
credit rows; an unknown problem counts as Easy. `--status --by ... --goal`
prices a goal's shortfall at the same weights (`Goal.needed`), and the
projection spends credits Easy first at 1 / 2 / 4 each. The replay on the live
ledger (154 credits, 153 problems, all Easy) left balance and debt unchanged.
