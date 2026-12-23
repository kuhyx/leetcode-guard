"""Rows of another PC, taken into this PC's ledger.

kuhy, 2026-12-23: a second PC started a ledger of its own, with no credit
and a debt of 299, and locked on a day the main PC had settled. Each PC has
its own ``/etc/workout-locker/hmac.key``, so a row another PC signed can not
verify here. The row is therefore signed again with this PC's key; its id,
kind, day, amount, detail, ``created_at`` and ``device`` stay as they came.
The trust is in the channel: every row is sealed with the shared crdt-sync
passphrase (``_e2e``), and a PC that can not unlock it does not sync.

Two rules keep a forged row out of that channel and a new PC equal to the
old one:

* **Only a row that verifies here is pushed** (:func:`pushable`). A row
  edited by hand fails its check, stays on this disk as before, and no other
  PC ever signs it.
* **A credit of another PC replaces a ``seen`` marker of the same id.** A PC
  that seeded alone marked the recent submissions as seen, and the PC that
  had the gate at the time holds the same ids as credits. Without this the
  two would differ by those credits for ever. No other row that is here is
  ever rewritten.
"""

from __future__ import annotations

from dataclasses import replace
from typing import TYPE_CHECKING

from leetcode_guard._ledger import CREDIT, SEEN, LedgerEntry, sign
from leetcode_guard._ledger_io import Ledger

if TYPE_CHECKING:
    from pathlib import Path


def pushable(ledger: Ledger) -> Ledger:
    """The rows this PC may publish: the ones its own key verifies."""
    return Ledger(
        entries={
            entry_id: entry
            for entry_id, entry in ledger.entries.items()
            if entry.verified
        },
        integrity_ok=ledger.integrity_ok,
    )


def _wanted(mine: LedgerEntry | None, theirs: LedgerEntry) -> bool:
    """Whether a merged row goes in: new here, or a credit over our marker."""
    if mine is None:
        return True
    return mine.kind == SEEN and theirs.kind == CREDIT


def take(
    ledger: Ledger, merged: list[LedgerEntry], *, key_file: Path | None = None
) -> int:
    """Put the merged rows the ledger lacks into it, signed with this PC's key.

    Returns:
        How many rows went in. The caller saves the ledger.
    """
    taken = 0
    for entry in merged:
        if not _wanted(ledger.entries.get(entry.entry_id), entry):
            continue
        ledger.entries[entry.entry_id] = sign(
            replace(entry, detail=dict(entry.detail), signature=None, verified=False),
            key_file=key_file,
        )
        taken += 1
    return taken
