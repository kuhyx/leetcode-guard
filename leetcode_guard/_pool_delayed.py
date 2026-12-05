"""Apply the delayed-check plan to a ranked suggestion list.

Split out of ``_pool_resolve``. Runs AFTER ``rank_pool`` and the unit ordering,
so the phase machine (``focus_key``) has already seen the full pool: a held twin
is hidden from what is SUGGESTED only, and phase, credits and debt cannot move.

* Held twins leave the ranked list BEFORE the live check, so its top-N backfills
  from the rows below.
* Re-queued checks come back AFTER it: they are solved already, so ``rank_pool``
  and the live check would drop them. Each goes right behind the last row of its
  unit (not at the top); without a curriculum, at the end.
* A ``fenced`` failure of the plan costs the delayed checks, never the list.
"""

from __future__ import annotations

import logging
from typing import TYPE_CHECKING, Final

from leetcode_guard._delayed_plan import DelayedPlan, read_plan
from leetcode_guard._problem import sort_key

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable

    from leetcode_guard._ledger_io import Ledger
    from leetcode_guard._problem import Problem

_logger: Final = logging.getLogger(__name__)


def plan_for(ledger: Ledger | None, solved: frozenset[str], now: float) -> DelayedPlan:
    """The plan for this resolution; empty without a ledger or on any failure."""
    if ledger is None:
        return DelayedPlan()
    try:
        return read_plan(ledger, solved, now=now)
    except Exception as exc:  # pylint: disable=broad-exception-caught
        _logger.warning("delayed checks unavailable: %s", type(exc).__name__)
        return DelayedPlan()


def without_held(ranked: list[Problem], plan: DelayedPlan) -> list[Problem]:
    """``ranked`` minus the twins still held back."""
    if not plan.held:
        return ranked
    return [problem for problem in ranked if problem.title_slug not in plan.held]


def with_requeued(
    ranked: list[Problem],
    pool: Iterable[Problem],
    plan: DelayedPlan,
    key: Callable[[Problem], tuple[int, ...]] | None,
) -> tuple[list[Problem], tuple[tuple[str, float], ...]]:
    """``ranked`` with the re-queued checks put back, and the offers it now shows."""
    present = {problem.title_slug for problem in ranked}
    back = {slug for slug in plan.requeued if slug not in present}
    result = list(ranked)
    if back:
        for problem in pool:
            if problem.title_slug in back and not problem.paid_only:
                result.insert(_after_unit(result, problem, key), problem)
                back.discard(problem.title_slug)
    shown = {problem.title_slug for problem in result}
    return result, tuple(pair for pair in plan.delayed if pair[0] in shown)


def _after_unit(
    ranked: list[Problem],
    problem: Problem,
    key: Callable[[Problem], tuple[int, ...]] | None,
) -> int:
    """The index right behind the last row ranked at or before ``problem``'s unit.

    Rows are sorted by difficulty, then the rank key (``focus_key``), as ``rank_pool`` does, so a unit with no problems left (all
    solved) puts its check where the unit would be: ahead of the later units,
    not buried past the end of the list.
    """
    if key is None:
        return len(ranked)

    def place(row: Problem) -> tuple[int, ...]:
        return (sort_key(row)[0], *key(row))

    mine = place(problem)
    last = -1
    for index, row in enumerate(ranked):
        if place(row) <= mine:
            last = index
    return last + 1
