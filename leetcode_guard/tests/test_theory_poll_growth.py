"""Theory minutes that grow between polls still mint once per 12, with the poll caches on."""

from __future__ import annotations

from datetime import datetime
from typing import TYPE_CHECKING

from leetcode_guard._ledger_io import Ledger, load_ledger
from leetcode_guard._theory_credit import poll_theory
from leetcode_guard.tests._theory_scenario import began, states, taught, world

if TYPE_CHECKING:
    from pathlib import Path

NOW = datetime(2026, 11, 24, 12, 0).astimezone()
DAY = NOW.date()


def _poll(ledger: Ledger, data_dir: Path, key: Path) -> list[str]:
    result = poll_theory(
        ledger, data_dir / "ledger.json", day=DAY, now=NOW, key_file=key
    )
    return [entry.entry_id for entry in result.minted]


def test_minutes_appended_between_polls_mint_one_credit_per_12(
    tmp_path, monkeypatch, data_dir: Path, hmac_key: Path
):
    """c890f31a: the tutor rows and pool are cached by content, so growth must show."""
    world(tmp_path, monkeypatch)
    states(hmac_key)
    began(hmac_key)
    ledger = Ledger()

    taught(hmac_key, NOW, ("a", 12))
    assert _poll(ledger, data_dir, hmac_key) == [f"theory:{DAY}:1"]
    assert _poll(ledger, data_dir, hmac_key) == []  # unchanged file: nothing new

    taught(hmac_key, NOW, ("a", 12), ("a", 12))  # the tutor appended 12 more
    assert _poll(ledger, data_dir, hmac_key) == [f"theory:{DAY}:2"]
    assert _poll(ledger, data_dir, hmac_key) == []

    taught(hmac_key, NOW, ("a", 12), ("a", 5), ("a", 7))  # same total, new rows
    assert _poll(ledger, data_dir, hmac_key) == []

    taught(hmac_key, NOW, ("a", 12), ("a", 5), ("a", 7), ("a", 11))  # 35: short of 36
    assert _poll(ledger, data_dir, hmac_key) == []

    taught(hmac_key, NOW, ("a", 12), ("a", 5), ("a", 7), ("a", 12))  # 36
    assert _poll(ledger, data_dir, hmac_key) == [f"theory:{DAY}:3"]

    saved = load_ledger(data_dir / "ledger.json", key_file=hmac_key)
    assert sorted(saved.entries) == [f"theory:{DAY}:{n}" for n in (1, 2, 3)]
