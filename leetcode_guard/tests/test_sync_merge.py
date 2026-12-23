"""Two PCs, two keys, one remote: both end with the same rows (2026-12-23).

The Yoga started a ledger of its own that morning: 20 ``seen`` markers, no
credit, a debt of 299 and a lock, on a day the main PC had settled. These
tests run the real ``sync_log`` and the real seal over an in-memory remote.
"""

from __future__ import annotations

from dataclasses import replace
from typing import TYPE_CHECKING

from leetcode_guard import _e2e, _sync
from leetcode_guard._ledger import CREDIT, SEEN, LedgerEntry, sign
from leetcode_guard._ledger_io import Ledger, append, load_ledger, save_ledger
from leetcode_guard._sync import sync_ledger
from leetcode_guard._sync_merge import pushable
from leetcode_guard.tests._ledger_fixtures import (
    MONDAY,
    NOW,
    add_charge,
    ledger_with_credits,
    make_hmac_key,
)
from leetcode_guard.tests._memory_remote import MemoryRemote

if TYPE_CHECKING:
    from pathlib import Path

    import pytest

LATER = NOW.replace(month=12, day=23)


class Pc:
    """One PC: its own folder, key, device id and ledger file."""

    def __init__(self, root: Path, monkeypatch: pytest.MonkeyPatch) -> None:
        root.mkdir()
        self.root = root
        self.key = make_hmac_key(root)
        self.path = root / "ledger.json"
        self.monkeypatch = monkeypatch

    def sync(self, remote: MemoryRemote) -> None:
        """One real sync of this PC against ``remote``."""
        self.monkeypatch.setattr(_sync, "SYNC_STATE_FILE", self.root / "state.json")
        self.monkeypatch.setattr(_e2e, "STATE_DIR", self.root / "e2e")
        assert sync_ledger(self.path, key_file=self.key, client=remote).pushed

    def ledger(self) -> Ledger:
        """This PC's ledger, checked with this PC's key."""
        return load_ledger(self.path, key_file=self.key)


def seen_marker(entry_id: str, key: Path) -> LedgerEntry:
    """A marker a PC that seeded alone wrote, later than the credit."""
    return sign(
        LedgerEntry(entry_id, SEEN, LATER.date().isoformat(), LATER.isoformat(), 0),
        key_file=key,
    )


def test_two_pcs_with_two_keys_end_with_the_same_rows(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """The second PC gets the first one's credits and charge, all verified."""
    main, yoga = Pc(tmp_path / "main", monkeypatch), Pc(tmp_path / "yoga", monkeypatch)
    held = ledger_with_credits(3, day=MONDAY, key_file=main.key)
    add_charge(held, MONDAY, key_file=main.key)
    save_ledger(main.path, held)
    remote = MemoryRemote()

    main.sync(remote)
    yoga.sync(remote)
    main.sync(remote)

    assert set(yoga.ledger().entries) == set(main.ledger().entries) == set(held.entries)
    assert all(entry.verified for entry in yoga.ledger().entries.values())
    assert all(entry.verified for entry in main.ledger().entries.values())
    assert yoga.ledger().tampered == main.ledger().tampered == 0


def test_a_credit_of_the_other_pc_replaces_a_seen_marker(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """The marker is newer than the credit and must still lose, on both PCs."""
    main, yoga = Pc(tmp_path / "main", monkeypatch), Pc(tmp_path / "yoga", monkeypatch)
    held = ledger_with_credits(1, day=MONDAY, key_file=main.key)
    (entry_id,) = held.entries
    save_ledger(main.path, held)
    alone = Ledger()
    append(alone, [seen_marker(entry_id, yoga.key)])
    save_ledger(yoga.path, alone)
    remote = MemoryRemote()

    yoga.sync(remote)
    main.sync(remote)
    yoga.sync(remote)
    main.sync(remote)

    assert main.ledger().entries[entry_id].kind == CREDIT
    taken = yoga.ledger().entries[entry_id]
    assert taken.kind == CREDIT
    assert taken.verified
    assert taken.created_at == held.entries[entry_id].created_at


def test_a_row_edited_by_hand_is_not_pushed(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """Else the other PC would sign a row this PC refuses."""
    main, yoga = Pc(tmp_path / "main", monkeypatch), Pc(tmp_path / "yoga", monkeypatch)
    held = ledger_with_credits(2, day=MONDAY, key_file=main.key)
    forged_id, honest_id = held.entries
    held.entries[forged_id] = replace(held.entries[forged_id], amount=50)
    save_ledger(main.path, held)
    remote = MemoryRemote()

    main.sync(remote)
    yoga.sync(remote)

    assert set(pushable(main.ledger()).entries) == {honest_id}
    assert set(yoga.ledger().entries) == {honest_id}
    assert main.ledger().entries[forged_id].amount == 50
