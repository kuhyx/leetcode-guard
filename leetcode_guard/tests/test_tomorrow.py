"""``--tomorrow``: tomorrow's lock window, opened today over the real ledger.

What must hold: the verdict is tomorrow's and carries the real debt; the window
is the demo's (closable, no study marker) yet reads the live due cards; nothing
is written; and the preview re-reads the ledger the one-minute harvester writes.
"""

from __future__ import annotations

from dataclasses import replace
from datetime import datetime, timedelta
from typing import TYPE_CHECKING, Any

import pytest

from leetcode_guard import _cli, _constants, _tomorrow
from leetcode_guard._auth import AuthState
from leetcode_guard._daycost import local_today
from leetcode_guard._debt import NO_DEBT
from leetcode_guard._gate import decide
from leetcode_guard._gate_state import GateState
from leetcode_guard._ledger_io import Ledger, load_ledger, save_ledger
from leetcode_guard._lock_tomorrow import TOMORROW, TomorrowGuard, tomorrow_note
from leetcode_guard._review_due import DueStatus
from leetcode_guard._settings import Client
from leetcode_guard.tests._guard_factories import create_guard
from leetcode_guard.tests._ledger_fixtures import NOW, add_charge
from leetcode_guard.tests._net_fixtures import (
    fake_post,
    recent_ac_result,
)
from leetcode_guard.tests._phase_fixtures import unit_pool
from leetcode_guard.tests._review_first_fixtures import SOLVE_R, write_module_due

if TYPE_CHECKING:
    from pathlib import Path

    from leetcode_guard._lock_deps import GuardDeps

TUESDAY = NOW.date() + timedelta(days=1)


def _locked() -> Any:
    """A Tuesday with nothing banked: locked, two short."""
    return decide(Ledger(), day=TUESDAY, now=NOW)


def test_the_summary_names_the_day_and_what_is_left_to_earn() -> None:
    """Locked for want of credits: the price and the shortfall, by name."""
    decision = _locked()
    line = _tomorrow.summary(decision)

    assert line.startswith(f"tomorrow Tuesday 2026-08-11: {decision.reason}")
    assert line.endswith(f"earn {decision.needed} more to free it")


def test_the_summary_of_a_lock_credits_cannot_lift_gives_only_the_reason() -> None:
    """An untrusted clock is not a shortfall: no "earn" line."""
    decision = replace(
        _locked(), state=GateState.LOCKED_CLOCK_UNTRUSTED, reason="clock moved back"
    )

    assert _tomorrow.summary(decision) == (
        "tomorrow Tuesday 2026-08-11: locked -- clock moved back"
    )


def test_the_summary_of_a_free_tomorrow_names_why() -> None:
    """A covered or free day says so, with the gate's state."""
    decision = replace(
        _locked(), state=GateState.UNLOCKED_FREE_DAY, reason="today is a free day"
    )

    assert "free -- free-day" in _tomorrow.summary(decision)


def test_tomorrow_is_one_day_after_today() -> None:
    """The preview's clock and date run one day ahead of the real one."""
    assert _tomorrow.tomorrow() == local_today() + timedelta(days=1)


@pytest.mark.usefixtures("data_dir")
def test_tomorrow_is_decided_on_the_real_ledger() -> None:
    """Nothing banked in the real ledger: tomorrow locks, and it is tomorrow."""
    decision = _tomorrow.decide_tomorrow()

    assert decision.day == local_today() + timedelta(days=1)
    assert decision.locked


@pytest.mark.usefixtures("data_dir")
def test_a_free_tomorrow_opens_no_window(monkeypatch, capsys) -> None:
    """With no lock tomorrow there is nothing to show; no client, no guard."""
    free = replace(_locked(), state=GateState.UNLOCKED_CHARGED_NOW, reason="paid")
    monkeypatch.setattr(_tomorrow, "decide_tomorrow", lambda: free)
    monkeypatch.setattr(
        _tomorrow, "build_client", lambda: pytest.fail("should not reach out")
    )

    assert _cli.main(["--tomorrow"]) == 0
    out = capsys.readouterr().out
    assert "free -- charged (paid)" in out
    assert "no lock tomorrow" in out


@pytest.mark.usefixtures("data_dir")
def test_a_locked_tomorrow_opens_a_read_only_preview(monkeypatch, capsys) -> None:
    """The window runs over the real ledger, demo-safe, writing nothing.

    The list is the pool cache's, with no live check (~7 s of throttled
    requests before the window): only the recent-solves probe asks LeetCode.
    """
    post = fake_post(recent_ac_result([]))
    pool = unit_pool()
    asked: list[object] = []

    def resolve(network: object, *_args: object, **_kwargs: object) -> object:
        asked.append(network)
        return pool

    monkeypatch.setattr(_tomorrow, "resolve_pool", resolve)
    monkeypatch.setattr(
        _tomorrow,
        "build_client",
        lambda: Client(post=post, auth=AuthState(cookies=None, note="-"), username="u"),
    )
    built: dict[str, Any] = {}

    class Recorder:
        """Stands in for the window: records how it was built and run."""

        def __init__(self, *, demo_mode: bool, deps: GuardDeps) -> None:
            built.update(demo=demo_mode, deps=deps)

        def run(self) -> None:
            built["ran"] = True

    monkeypatch.setattr(_tomorrow, "TomorrowGuard", Recorder)

    assert _cli.main(["--tomorrow"]) == 0

    deps: GuardDeps = built["deps"]
    assert built["demo"]
    assert built["ran"]
    assert not deps.write_ledger
    assert deps.seams.preview
    assert deps.ledger_path == _constants.LEDGER_FILE
    assert deps.escape_path == _constants.DEMO_ESCAPE_HISTORY_FILE
    assert deps.seams.incident_path == _constants.DEMO_NETWORK_INCIDENTS_FILE
    assert local_today(now=deps.moment()) == local_today() + timedelta(days=1)
    assert deps.pool is pool
    assert asked == [None]
    assert not _constants.LEDGER_FILE.exists()
    assert capsys.readouterr().out.count("more to free it") == 2


def test_the_preview_marks_its_day_first(tmp_path: Path) -> None:
    """The first note is tomorrow's mark, so it is never taken for today."""
    guard, _ = create_guard(tmp_path, preview=True, write_ledger=False, seeded=True)

    assert isinstance(guard, TomorrowGuard)
    assert guard.model.notes[0] == tomorrow_note(NOW)
    assert tomorrow_note(NOW) == f"{TOMORROW} Mon 10.08"
    assert not guard.remembers_study


def test_the_preview_reads_the_live_due_cards_the_demo_does_not(
    tmp_path: Path,
) -> None:
    """The demo's due cards are a fixture; the preview's are the tutor's."""
    for sub in ("p", "d"):
        (tmp_path / sub).mkdir()
    preview, _ = create_guard(
        tmp_path / "p", preview=True, write_ledger=False, seeded=True
    )
    demo, _ = create_guard(tmp_path / "d", seeded=True)

    assert not preview.run_state.phases._demo
    assert demo.run_state.phases._demo


def test_the_preview_prices_the_real_debt(tmp_path: Path, debt_starts) -> None:
    """The demo shows no debt (its ledger is a fixture); the preview the real one."""
    debt_starts(NOW.date() - timedelta(days=7))
    for sub in ("p", "d"):
        (tmp_path / sub).mkdir()
    preview, _ = create_guard(
        tmp_path / "p", preview=True, write_ledger=False, seeded=True
    )
    demo, _ = create_guard(tmp_path / "d", seeded=True)

    assert preview.decision().debt != NO_DEBT
    assert demo.decision().debt == NO_DEBT


def test_each_poll_rereads_the_ledger_and_writes_none(
    tmp_path: Path, hmac_key: Path
) -> None:
    """A row the harvester wrote shows up; the preview adds none of its own."""
    guard, _ = create_guard(
        tmp_path, preview=True, write_ledger=False, seeded=True, key_file=hmac_key
    )
    path = guard.deps.ledger_path
    on_disk = load_ledger(path, key_file=hmac_key)
    add_charge(on_disk, TUESDAY, key_file=hmac_key)
    save_ledger(path, on_disk)
    before = path.read_bytes()

    guard.poll_work()

    assert guard.ledger.has(f"charge:{TUESDAY.isoformat()}")
    assert path.read_bytes() == before


def test_the_preview_shows_only_the_cards_due_now(
    tmp_path: Path, hmac_key: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """A card due later today is due at tomorrow's clock, yet cannot be reviewed now.

    Its review row would hide the problems that can be solved now (2026-12-07:
    ``↻ 4`` opened a tutor with nothing due). The real lock reads its own clock.
    """
    monkeypatch.setattr("leetcode_guard._lock_phase.find_tutor", lambda: "/x/tutor")
    wall = datetime.now().astimezone()
    write_module_due(hmac_key, [int((wall + timedelta(hours=1)).timestamp() * 1000)])
    for sub in ("p", "r"):
        (tmp_path / sub).mkdir()
    common: dict[str, Any] = {
        "seeded": True,
        "key_file": hmac_key,
        "pool": unit_pool(),
        "phase": lambda: SOLVE_R,
        "now": wall + timedelta(days=1),
    }
    preview, _ = create_guard(
        tmp_path / "p", preview=True, write_ledger=False, **common
    )
    real, _ = create_guard(tmp_path / "r", demo_mode=False, **common)

    assert preview.run_state.phases.review is not None
    assert preview.run_state.phases.review.status is DueStatus.CLEAR
    assert real.run_state.phases.review is not None
    assert real.run_state.phases.review.status is DueStatus.DUE
