"""A production run takes the other PCs' rows before the gate decides.

The Yoga, 2026-12-23: its first run found no ledger, seeded one of its own
and locked, on a day the main PC had settled.
"""

from __future__ import annotations

from typing import TYPE_CHECKING
from unittest.mock import MagicMock

import pytest

from leetcode_guard import _cli
from leetcode_guard._daycost import local_today
from leetcode_guard._ledger_io import Ledger, save_ledger
from leetcode_guard.tests._cli_fixtures import assert_production_exits_unarmed
from leetcode_guard.tests._ledger_fixtures import add_charge
from leetcode_guard.tests._net_fixtures import pool_result, recent_ac_result
from leetcode_guard.tests.test_cli import stub_client

if TYPE_CHECKING:
    from pathlib import Path


def test_production_syncs_before_the_gate_decides(
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    data_dir: Path,
    hmac_key: Path,
) -> None:
    """A PC with no ledger gets today's charge from the sync and does not lock."""
    synced: list[Path] = []

    def bring_the_charge(path: Path) -> None:
        synced.append(path)
        rows = Ledger()
        add_charge(rows, local_today(), key_file=hmac_key)
        assert save_ledger(path, rows)

    monkeypatch.setattr(_cli, "sync_quietly", bring_the_charge)

    assert_production_exits_unarmed(monkeypatch, capsys)
    assert synced == [data_dir / "ledger.json"]


@pytest.mark.usefixtures("data_dir")
def test_a_demo_run_does_not_sync(monkeypatch: pytest.MonkeyPatch) -> None:
    """The demo ledger is a scratch file: no other PC ever gets its rows."""
    monkeypatch.setattr(
        _cli, "sync_quietly", lambda _path: pytest.fail("the demo run synced")
    )
    stub_client(monkeypatch, recent_ac_result([]), pool_result([], total=0))
    guard = MagicMock()
    monkeypatch.setattr(_cli, "LeetcodeGuard", guard)

    assert _cli.main([]) == 0
    guard.return_value.run.assert_called_once_with()
