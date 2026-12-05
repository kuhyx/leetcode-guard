"""The harvester's delayed-checks step: record offers and solves, nothing else.

Run last, fenced (``_display_lines.delayed_line``), after the harvest lock is
released. It is the ONLY writer of ``delayed_checks_seen.json``
(``_delayed_seen``): the read-only ``--status``, the snapshot and the MCP
server compute the same plan but never write it.

For each offered check not yet recorded it stores ``offered_at``; for each
offered check whose signed ledger credit now exists at or after ``offered_at``
it stores ``accepted_submission_id`` and ``solved_at`` -- the tutor's
post-mortem reads that to report the solve as a delayed check. Credits, charges
and the lock never read the file (``test_display_only_imports.py``).
"""

from __future__ import annotations

import time
from typing import TYPE_CHECKING

from leetcode_guard import _constants
from leetcode_guard._delayed_plan import read_plan
from leetcode_guard._delayed_seen import Seen, locked, read_seen, write_seen
from leetcode_guard._ledger_io import load_ledger, solved_slugs

if TYPE_CHECKING:
    from collections.abc import Callable
    from pathlib import Path


def delayed_line(
    *, clock: Callable[[], float] = time.time, key_file: Path | None = None
) -> str:
    """Record this run's delayed-check offers and solves; describe it for the journal.

    Args:
        clock: Unix seconds; injected so a test can move the 7-day clock.
        key_file: The ledger's HMAC key override, for tests.

    Returns:
        ``2 offered, 1 solved, 1 held`` -- counts at this instant -- plus
        ``(recorded N)`` when the record changed.
    """
    ledger = load_ledger(_constants.LEDGER_FILE, key_file=key_file)
    current = read_plan(ledger, solved_slugs(ledger), now=clock())
    wrote = 0
    with locked():
        seen = read_seen()
        for offer in current.unrecorded:
            if offer.slug not in seen:
                seen[offer.slug] = Seen(offer.kind, offer.unit, offer.offered_at)
                wrote += 1
        for solve in current.solves:
            old = seen.get(solve.slug)
            if old is None or old.solved_at is None:
                seen[solve.slug] = Seen(
                    solve.kind,
                    solve.unit,
                    solve.offered_at,
                    solve.submission_id,
                    solve.solved_at,
                )
                wrote += 1
        if wrote:
            write_seen(seen)
    line = (
        f"{len(current.offers)} offered, {len(current.solves)} solved, "
        f"{len(current.held)} held"
    )
    return f"{line} (recorded {wrote})" if wrote else line
