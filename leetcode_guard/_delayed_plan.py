"""Which problems are offered as delayed checks, and which twins are held back.

Two sources, one mechanism (a problem shown with the delayed-check marker that
does not count as practice):

* **Re-queued checks** (``delayed_checks.json``): solved once, offered again
  after the unit's edited cards were reviewed (``_delayed_gate``).
* **Twins** (``coverage.json``, ``_twins``): the ``hold`` problem stays OFF the
  list until :data:`HOLD_SECONDS` after the ``keep`` problem was accepted (the
  signed ledger credit's ``submitted_at``), then comes back as a delayed check.
  A ``keep`` never accepted keeps its ``hold`` hidden; an already-solved
  ``hold`` is not offered.

**Display-only, and it decides nothing.** Credits, charges, the lock and the
phase never read it (``test_display_only_imports.py``): a held twin is merely
not suggested, and solving it anyway still credits; a delayed solve credits as
any other. The plan is a pure function of its inputs (:func:`plan`) plus a
fenced reader (:func:`read_plan`) that never raises.

The offer is remembered in ``delayed_checks_seen.json`` (``_delayed_seen``,
written by the harvester only): once recorded, an offer stays until the problem
is solved at or after ``offered_at``, even if a later card edit closes the gate.
"""

from __future__ import annotations

from dataclasses import dataclass, field
import logging
from typing import TYPE_CHECKING, Final

from leetcode_guard import _theory
from leetcode_guard._curriculum import load_curriculum
from leetcode_guard._delayed_checks import load_delayed_checks
from leetcode_guard._delayed_gate import gate_opened_at
from leetcode_guard._delayed_seen import Seen, read_seen
from leetcode_guard._delayed_view import ledger_credits
from leetcode_guard._twins import read_twins

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping

    from leetcode_guard._delayed_checks import DelayedChecks
    from leetcode_guard._delayed_view import Credit
    from leetcode_guard._ledger_io import Ledger
    from leetcode_guard._twins import Twin

_logger: Final = logging.getLogger(__name__)

HOLD_SECONDS: Final = 7 * 24 * 3600
"""How long a ``hold`` twin stays hidden after its ``keep`` was accepted."""


@dataclass(frozen=True)
class Offer:
    """A delayed check visible now."""

    slug: str
    kind: str
    """``requeue`` or ``twin``."""
    unit: str
    offered_at: float


@dataclass(frozen=True)
class Solve:
    """An offered check that has since been solved."""

    slug: str
    kind: str
    unit: str
    offered_at: float
    submission_id: str
    solved_at: float


@dataclass(frozen=True)
class DelayedPlan:
    """The offers, the held twins, and the solves to record."""

    offers: tuple[Offer, ...] = ()
    held: frozenset[str] = frozenset()
    solves: tuple[Solve, ...] = ()
    unrecorded: tuple[Offer, ...] = field(default=())
    """Offers not yet in the record (the harvester writes them)."""

    @property
    def delayed(self) -> tuple[tuple[str, float], ...]:
        """``(slug, offered_at)`` of each offer, for ``PoolResolution.delayed``."""
        return tuple((offer.slug, offer.offered_at) for offer in self.offers)

    @property
    def requeued(self) -> tuple[str, ...]:
        """The offered slugs that were solved before and must be re-added."""
        return tuple(offer.slug for offer in self.offers if offer.kind == "requeue")


def _first_since(
    credits: Mapping[str, tuple[Credit, ...]], slug: str, offered_at: float
) -> Credit | None:
    """The earliest signed credit for ``slug`` at or after ``offered_at``."""
    return next((c for c in credits.get(slug, ()) if c.at >= offered_at), None)


def _candidates(
    checks: DelayedChecks | None,
    gate_at: float | None,
    twins: Iterable[Twin],
    credits: Mapping[str, tuple[Credit, ...]],
    now: float,
) -> tuple[list[tuple[str, str, str, float | None]], set[str]]:
    """``(slug, kind, unit, offered_at-or-None)`` per candidate, and the held slugs."""
    found: list[tuple[str, str, str, float | None]] = []
    if checks is not None:
        found.extend((slug, "requeue", checks.unit, gate_at) for slug in checks.slugs)
    held: set[str] = set()
    for twin in twins:
        earned = credits.get(twin.keep)
        due = earned[0].at + HOLD_SECONDS if earned else None
        if due is None or now < due:
            held.add(twin.hold)
        else:
            found.append((twin.hold, "twin", twin.module, due))
    return found, held


@dataclass(frozen=True)
class Sources:
    """What may be offered: the shipped list, its gate, and the tutor's twins."""

    checks: DelayedChecks | None
    """The shipped list, or ``None`` for none."""
    gate_at: float | None
    """When the gate opened (``_delayed_gate``); ``None`` = closed."""
    twins: Iterable[Twin]
    """The tutor's twin pairs."""


def plan(
    sources: Sources,
    *,
    credits: Mapping[str, tuple[Credit, ...]],
    seen: Mapping[str, Seen],
    solved: frozenset[str],
    now: float,
) -> DelayedPlan:
    """The delayed-check plan at ``now``; pure.

    Args:
        sources: The shipped list, its gate and the twins.
        credits: Verified signed credits by slug, earliest first.
        seen: The record the harvester keeps.
        solved: Every slug known solved (ledger, any kind).
        now: Unix seconds.
    """
    candidates, held = _candidates(
        sources.checks, sources.gate_at, sources.twins, credits, now
    )
    offers: list[Offer] = []
    solves: list[Solve] = []
    unrecorded: list[Offer] = []
    for slug, kind, unit, fresh in candidates:
        record = seen.get(slug)
        offered_at = record.offered_at if record is not None else fresh
        if offered_at is None:
            continue
        done = _first_since(credits, slug, offered_at)
        if record is not None and record.solved_at is not None:
            held.discard(slug)
            continue
        if done is not None:
            solves.append(
                Solve(slug, kind, unit, offered_at, done.submission_id, done.at)
            )
            held.discard(slug)
            continue
        if kind == "twin" and slug in solved:
            # Solved before it was ever due: nothing to check any more.
            held.discard(slug)
            continue
        offer = Offer(slug, kind, unit, offered_at)
        offers.append(offer)
        held.discard(slug)
        if record is None:
            unrecorded.append(offer)
    return DelayedPlan(
        offers=tuple(offers),
        held=frozenset(held),
        solves=tuple(solves),
        unrecorded=tuple(unrecorded),
    )


def read_plan(ledger: Ledger, solved: frozenset[str], *, now: float) -> DelayedPlan:
    """The plan from the real files; an empty plan (WARNING) on any failure."""
    try:
        checks = load_delayed_checks()
        root = _theory.TUTOR_DATA_DIR
        curriculum = load_curriculum()
        subjects = (
            [unit.subject for unit in curriculum.units if unit.subject]
            if curriculum
            else []
        )
        if checks is not None:
            subjects.append(checks.subject)
        return plan(
            Sources(
                checks=checks,
                gate_at=None if checks is None else gate_opened_at(checks, root),
                twins=read_twins(subjects, root),
            ),
            credits=ledger_credits(ledger),
            seen=read_seen(),
            solved=solved,
            now=now,
        )
    except Exception as exc:  # pylint: disable=broad-exception-caught
        _logger.warning(
            "delayed checks unavailable, offering none: %s",
            type(exc).__name__,
            exc_info=True,
        )
        return DelayedPlan()
