"""What the lock's repaint needs to know about delayed checks, with no tutor reads.

``_delayed_plan`` (display-only) decides which problems are offered; this
module is the small, pure part the lock's poll and the snapshot share: the
signed credits' times, and which "solved" slugs must not hide an offered
delayed check.

A delayed check is a problem solved BEFORE it was offered (the three
prefix-sums re-queues were all solved in the first round), so the usual "solved
problems are dropped" rule would hide it. It stays on the list until a solve
at or after ``offered_at`` exists -- a credit in the signed ledger or a
submission in the lock's probe. Nothing here decides: it reads verified ledger
rows (a row that fails its HMAC is not a solve) and only changes what is shown.
"""

from __future__ import annotations

from dataclasses import dataclass
import logging
from typing import TYPE_CHECKING, Final

from leetcode_guard._ledger import CREDIT

if TYPE_CHECKING:
    from collections.abc import Iterable

    from leetcode_guard._ledger_io import Ledger

_logger: Final = logging.getLogger(__name__)

_CREDIT_PREFIX = "ac:"


@dataclass(frozen=True)
class Credit:
    """One signed credit: which accepted submission, and when it was submitted."""

    submission_id: str
    at: float
    """Unix seconds, ``detail["submitted_at"]``."""


def ledger_credits(ledger: Ledger) -> dict[str, tuple[Credit, ...]]:
    """Every VERIFIED ``ac:<id>`` credit by slug, earliest first."""
    found: dict[str, list[Credit]] = {}
    for entry in ledger.entries.values():
        slug = entry.detail.get("title_slug")
        if (
            entry.kind != CREDIT
            or not entry.verified
            or not entry.entry_id.startswith(_CREDIT_PREFIX)
            or not slug
        ):
            continue
        try:
            at = float(entry.detail.get("submitted_at", ""))
        except ValueError:
            _logger.warning(
                "ledger credit %s has an unreadable submitted_at, ignored",
                entry.entry_id,
            )
            continue
        found.setdefault(slug, []).append(
            Credit(entry.entry_id.removeprefix(_CREDIT_PREFIX), at)
        )
    return {
        slug: tuple(sorted(rows, key=lambda c: c.at)) for slug, rows in found.items()
    }


def view_solved(
    solved: frozenset[str],
    delayed: Iterable[tuple[str, float]],
    solves: Iterable[tuple[str, float]],
) -> frozenset[str]:
    """``solved`` without the delayed checks still open.

    Args:
        solved: Every slug known solved.
        delayed: ``(slug, offered_at)`` of each offered delayed check.
        solves: ``(slug, submitted_at)`` of each solve with a known time.

    Returns:
        ``solved`` minus the delayed slugs with no solve at or after their
        ``offered_at``.
    """
    pairs = tuple(solves)
    hidden = {
        slug
        for slug, offered_at in delayed
        if slug in solved
        and not any(done == slug and at >= offered_at for done, at in pairs)
    }
    return solved - hidden if hidden else solved
